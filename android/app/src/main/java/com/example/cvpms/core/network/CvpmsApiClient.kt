package com.example.cvpms.core.network

import com.example.cvpms.BuildConfig
import com.example.cvpms.formatDeviceDateTime
import com.example.cvpms.core.auth.SecureSessionStore
import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonNull
import com.google.gson.JsonObject
import com.google.gson.Gson
import com.google.gson.GsonBuilder
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.OkHttpClient
import retrofit2.HttpException
import retrofit2.Response
import retrofit2.Retrofit
import retrofit2.converter.gson.GsonConverterFactory
import java.io.IOException
import java.util.Base64
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit

/**
 * Keeps the existing Compose screen API stable while replacing the old Django routes
 * with Supabase Auth, PostgREST reads, and the project's security-checked RPC functions.
 */
internal class SessionExpiredException(message: String) : IOException(message)
internal class CvpmsAccountNotActiveException(val status: String) : Exception()

/**
 * Keep explicit JSON nulls in request bodies. PostgREST resolves named RPC calls
 * from the supplied argument names; Gson's default configuration silently omits
 * JsonNull object members and makes optional RPC arguments look missing.
 */
internal fun createCvpmsRequestGson(): Gson =
    GsonBuilder().serializeNulls().create()

class CvpmsApiClient(private val sessions: SecureSessionStore) {
    private val api: SupabaseApi
    private val apiKey = BuildConfig.SUPABASE_PUBLISHABLE_KEY.trim()
    private val refreshMutex = Mutex()

    init {
        val baseUrl = BuildConfig.SUPABASE_URL.trimEnd('/') + "/"
        require(baseUrl.startsWith("https://")) { "Supabase URL must use HTTPS." }
        api = Retrofit.Builder()
            .baseUrl(baseUrl)
            .client(
                OkHttpClient.Builder()
                    .connectTimeout(20, TimeUnit.SECONDS)
                    .readTimeout(30, TimeUnit.SECONDS)
                    .writeTimeout(30, TimeUnit.SECONDS)
                    .retryOnConnectionFailure(true)
                    .build()
            )
            .addConverterFactory(GsonConverterFactory.create(createCvpmsRequestGson()))
            .build()
            .create(SupabaseApi::class.java)
    }

    private fun ensureConfigured() {
        check(apiKey.startsWith("sb_publishable_")) {
            "Add your Supabase publishable key to android/local.properties (supabase.publishableKey)."
        }
    }

    private fun bearer(token: String) = "Bearer $token"

    private fun <T> body(response: Response<T>): T {
        if (!response.isSuccessful) throw HttpException(response)
        return response.body() ?: throw IOException("Supabase returned an empty response.")
    }

    private fun <T> nullableBody(response: Response<T>): T? {
        if (!response.isSuccessful) throw HttpException(response)
        return response.body()
    }

    private fun tokenExpiryEpochSeconds(token: String): Long? = try {
        val payload = token.split('.').getOrNull(1) ?: return null
        val decoded = Base64.getUrlDecoder().decode(payload)
        val claims = com.google.gson.JsonParser.parseString(String(decoded, Charsets.UTF_8)).asJsonObject
        claims.get("exp")?.takeUnless { it.isJsonNull }?.asLong
    } catch (_: Exception) {
        null
    }

    private fun tokenNeedsRefresh(token: String): Boolean {
        val expiresAt = tokenExpiryEpochSeconds(token) ?: return false
        // Refresh slightly early to handle device clock skew and slow mobile networks.
        return expiresAt <= Instant.now().epochSecond + 90
    }

    private fun hasMissingSessionClaim(response: Response<*>): Boolean {
        if (response.code() !in setOf(400, 401, 403)) return false
        val body = try {
            val errorBody = response.errorBody() ?: return false
            val source = errorBody.source()
            source.request(Long.MAX_VALUE)
            source.buffer.clone().readUtf8().lowercase()
        } catch (_: Exception) {
            return false
        }
        return body.contains("session from session_id claim in jwt does not exist") ||
            (body.contains("session_id claim") && body.contains("does not exist")) ||
            body.contains("session_not_found")
    }

    private fun throwIfSessionMissing(response: Response<*>) {
        if (hasMissingSessionClaim(response)) {
            sessions.clear()
            throw SessionExpiredException("Your CVPMS session is no longer valid. Please sign in again.")
        }
    }

    private suspend fun refreshAfterUnauthorized(previousToken: String): String = refreshMutex.withLock {
        val latest = sessions.accessToken()
        if (!latest.isNullOrBlank() && latest != previousToken && !tokenNeedsRefresh(latest)) {
            return@withLock latest
        }

        val refresh = sessions.refreshToken()
        if (refresh.isNullOrBlank()) {
            sessions.clear()
            throw SessionExpiredException("Your session has expired. Please sign in again.")
        }

        val response = try {
            api.token(apiKey, "refresh_token", jsonObject("refresh_token" to refresh))
        } catch (e: Exception) {
            throw e
        }
        throwIfSessionMissing(response)
        if (!response.isSuccessful) {
            if (response.code() in setOf(400, 401, 403)) sessions.clear()
            throw HttpException(response)
        }

        val data = response.body() ?: throw IOException("Supabase returned an empty refresh response.")
        val access = data.get("access_token")?.asString.orEmpty()
        val nextRefresh = data.get("refresh_token")?.asString ?: refresh
        if (access.isBlank()) throw IOException("Supabase did not return a refreshed access token.")
        sessions.save(access, nextRefresh)
        access
    }

    private suspend fun <T> authenticated(call: suspend (String) -> Response<T>): Response<T> {
        ensureConfigured()
        val initial = sessions.accessToken()
        if (initial.isNullOrBlank()) throw SessionExpiredException("Please sign in again.")

        var activeToken = if (tokenNeedsRefresh(initial)) refreshAfterUnauthorized(initial) else initial
        var response = call(bearer(activeToken))
        throwIfSessionMissing(response)
        if (response.code() == 401) {
            activeToken = refreshAfterUnauthorized(activeToken)
            response = call(bearer(activeToken))
            throwIfSessionMissing(response)
        }
        if (!response.isSuccessful) throw HttpException(response)
        return response
    }

    private suspend fun select(table: String, query: Map<String, String>): JsonElement {
        val response = authenticated { auth -> api.select(table, query, apiKey, auth) }
        return nullableBody(response) ?: JsonNull.INSTANCE
    }

    private suspend fun rpc(function: String, args: JsonObject = JsonObject()): JsonElement {
        val response = authenticated { auth -> api.rpc(function, apiKey, auth, args) }
        return nullableBody(response) ?: JsonNull.INSTANCE
    }

    private suspend fun currentAuthUser(): JsonObject {
        val response = authenticated { auth -> api.authUser(apiKey, auth) }
        return body(response)
    }

    private fun success(data: JsonElement = JsonNull.INSTANCE, message: String = "Request completed."): JsonObject =
        JsonObject().apply {
            addProperty("success", true)
            add("data", data)
            addProperty("message", message)
        }

    private fun failure(message: String): JsonObject = JsonObject().apply {
        addProperty("success", false)
        add("data", JsonNull.INSTANCE)
        addProperty("message", message)
    }

    private fun asArray(element: JsonElement): JsonArray = when {
        element.isJsonArray -> element.asJsonArray
        element.isJsonObject -> JsonArray().apply { add(element) }
        else -> JsonArray()
    }

    private fun firstObject(element: JsonElement): JsonObject? = asArray(element).firstOrNull()?.takeIf { it.isJsonObject }?.asJsonObject

    private fun objectOrNull(source: JsonObject, key: String): JsonObject? =
        source.get(key)?.takeIf { it.isJsonObject }?.asJsonObject

    private fun string(obj: JsonObject, key: String, fallback: String = ""): String =
        try { obj.get(key)?.takeUnless { it.isJsonNull }?.asString ?: fallback } catch (_: Exception) { fallback }

    private fun upper(value: String): String = value.uppercase()

    private fun profileStatus(value: String): String = when (value.lowercase()) {
        "pending" -> "PENDING_APPROVAL"
        "active" -> "ACTIVE"
        "rejected" -> "REJECTED"
        "suspended" -> "SUSPENDED"
        else -> upper(value)
    }

    private fun unitCode(unit: JsonObject?): String {
        if (unit == null) return ""
        val block = string(unit, "block_name")
        val floor = string(unit, "floor_label")
        val number = string(unit, "unit_number")
        return listOf(block, floor, number).filter { it.isNotBlank() }.joinToString(" / ")
    }

    private fun normalizeUnit(unit: JsonObject): JsonObject = JsonObject().apply {
        add("id", unit.get("residential_units_id") ?: JsonNull.INSTANCE)
        add("residential_units_id", unit.get("residential_units_id") ?: JsonNull.INSTANCE)
        addProperty("unit_code", unitCode(unit))
        addProperty("block", string(unit, "block_name"))
        addProperty("unit_number", string(unit, "unit_number"))
        addProperty("floor_label", string(unit, "floor_label"))
        addProperty("status", if (unit.get("is_active")?.asBoolean == true) "ACTIVE" else "INACTIVE")
    }

    private suspend fun profileMe(): JsonObject {
        val authUser = currentAuthUser()
        val userId = string(authUser, "id")
        if (userId.isBlank()) throw IOException("The authenticated user ID was not returned.")
        val profileRows = asArray(
            select("profiles", mapOf("select" to "profiles_id,id,full_name,phone,app_role,account_status,created_at", "id" to "eq.$userId"))
        )
        val profile = profileRows.firstOrNull()?.takeIf { it.isJsonObject }?.asJsonObject
            ?: throw IOException("Your CVPMS profile has not been created. Please contact the administrator.")
        val profileId = string(profile, "profiles_id")
        if (profileId.isBlank()) throw IOException("Your CVPMS Profile identifier is missing.")
        val memberships = asArray(
            select("unit_memberships", mapOf("select" to "residential_units_id", "profiles_id" to "eq.$profileId", "is_active" to "eq.true"))
        )
        val role = string(profile, "app_role", "resident").uppercase()
        val status = profileStatus(string(profile, "account_status", "pending"))
        if (status != "ACTIVE") {
            throw CvpmsAccountNotActiveException(status)
        }
        val data = profile.deepCopy().apply {
            addProperty("auth_user_id", userId)
            addProperty("display_name", string(profile, "full_name", "CVPMS User"))
            addProperty("email", string(authUser, "email"))
            addProperty("role", role)
            addProperty("status", status)
        }
        if (role == "RESIDENT") {
            val activeMembership = memberships.firstOrNull { it.isJsonObject }
            val unitId = activeMembership?.asJsonObject?.let { string(it, "residential_units_id") }.orEmpty()
            if (unitId.isNotBlank()) {
                val unit = firstObject(select("residential_units", mapOf(
                    "select" to "residential_units_id,block_name,unit_number,floor_label",
                    "residential_units_id" to "eq.$unitId",
                )))
                if (unit != null) {
                    data.addProperty("residential_units_id", unitId)
                    data.addProperty("unit_code", unitCode(unit))
                }
            }
        }
        return data
    }

    private suspend fun dashboard(): JsonObject {
        val me = profileMe()
        val role = string(me, "role", "RESIDENT")
        val data = JsonObject()
        when (role) {
            "ADMIN" -> {
                val accounts = asArray(rpc("admin_list_accounts"))
                val units = asArray(select("residential_units", mapOf("select" to "residential_units_id")))
                val visitors = asArray(select("visitor_records", mapOf("select" to "visitor_records_id", "status" to "eq.checked_in")))
                val parcels = asArray(select("parcels", mapOf("select" to "parcels_id", "status" to "in.(received,notified)")))
                data.addProperty("Accounts", accounts.size())
                data.addProperty("Residents", accounts.count { it.isJsonObject && string(it.asJsonObject, "app_role") == "resident" && string(it.asJsonObject, "account_status") == "active" })
                data.addProperty("Residential units", units.size())
                data.addProperty("Visitors on site", visitors.size())
                data.addProperty("Parcels awaiting collection", parcels.size())
            }
            "GUARD" -> {
                val visitors = asArray(select("visitor_records", mapOf("select" to "visitor_records_id", "status" to "eq.checked_in")))
                val parcels = asArray(select("parcels", mapOf("select" to "parcels_id", "status" to "in.(received,notified)")))
                val since = java.time.Instant.now().minus(1, java.time.temporal.ChronoUnit.DAYS)
                val collections = asArray(select("parcel_collections", mapOf(
                    "select" to "parcel_collections_id,parcel_collection_verifiers!inner(verified_at)",
                    "parcel_collection_verifiers.verified_at" to "gte.$since",
                )))
                data.addProperty("Visitors on site", visitors.size())
                data.addProperty("Parcels awaiting collection", parcels.size())
                data.addProperty("Collections (last 24 hours)", collections.size())
            }
            else -> {
                val profileId = required(me, "profiles_id")
                // RLS intentionally lets Residents inspect other active memberships and
                // visitor pre-approvals in their shared Unit. Dashboard "My" counters
                // must still match the personal My Unit / My Visitor Passes read models.
                val units = asArray(select("unit_memberships", mapOf(
                    "select" to "residential_units_id",
                    "profiles_id" to "eq.$profileId",
                    "is_active" to "eq.true",
                )))
                val preapprovals = asArray(select("visitor_pre_approvals", mapOf(
                    "select" to "visitor_pre_approvals_id",
                    "profiles_id" to "eq.$profileId",
                )))
                val visitors = asArray(select("visitor_records", mapOf("select" to "visitor_records_id")))
                val parcels = asArray(select("parcels", mapOf("select" to "parcels_id", "status" to "in.(received,notified)")))
                val notifications = asArray(select("parcel_notifications", mapOf("select" to "parcel_notifications_id", "read_at" to "is.null")))
                data.addProperty("My units", units.size())
                data.addProperty("Visitor passes", preapprovals.size())
                data.addProperty("Visitor records", visitors.size())
                data.addProperty("Parcels awaiting collection", parcels.size())
                data.addProperty("Unread parcel notifications", notifications.size())
                if (me.has("residential_units_id")) data.add("residential_units_id", me.get("residential_units_id"))
                if (me.has("unit_code")) data.add("unit_code", me.get("unit_code"))
            }
        }
        return success(data, "Dashboard updated.")
    }

    private suspend fun units(): JsonObject {
        val rows = asArray(select("residential_units", mapOf(
            "select" to "residential_units_id,block_name,unit_number,floor_label,is_active,created_at,updated_at",
            "order" to "block_name.asc,unit_number.asc",
        )))
        val memberships = asArray(select("unit_memberships", mapOf("select" to "residential_units_id", "is_active" to "eq.true")))
        val currentRole = string(profileMe(), "role", "")
        // Older hosted schemas may not yet expose this Admin-only RPC. A missing
        // RPC/schema-cache entry must not block the Units page or be treated as
        // "no key": key actions remain disabled until the status is known.
        val keyStatuses: JsonArray? = if (currentRole == "ADMIN") {
            try {
                asArray(rpc("admin_list_unit_access_key_status"))
            } catch (_: Exception) {
                null
            }
        } else {
            JsonArray()
        }
        val data = JsonArray()
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val item = normalizeUnit(row.asJsonObject)
            val id = string(item, "id")
            item.addProperty("member_count", memberships.count { it.isJsonObject && string(it.asJsonObject, "residential_units_id") == id })
            if (keyStatuses == null) {
                item.add("has_active_access_key", JsonNull.INSTANCE)
                item.addProperty("key_status_unavailable", true)
            } else {
                val keyStatusRow = keyStatuses.firstOrNull {
                    it.isJsonObject && string(it.asJsonObject, "residential_units_id") == id
                }?.asJsonObject
                item.addProperty("has_active_access_key", keyStatusRow?.get("has_active_access_key")?.takeUnless { it.isJsonNull }?.asBoolean ?: false)
                item.add("unit_key_version", keyStatusRow?.get("key_created_at")?.takeUnless { it.isJsonNull } ?: JsonNull.INSTANCE)
                item.addProperty("key_status_unavailable", false)
            }
            data.add(item)
        }
        return success(data, "Residential units loaded.")
    }

    private suspend fun accounts(residentsOnly: Boolean): JsonObject {
        val rows = asArray(rpc("admin_list_accounts"))
        // This read model is only reached through the Admin-only account routes.
        // Include active Unit links so Account Details can show the real assignment.
        val membershipRows = asArray(select("unit_memberships", mapOf(
            "select" to "profiles_id,residential_units_id,is_active",
            "is_active" to "eq.true",
        )))
        val unitRows = asArray(select("residential_units", mapOf(
            "select" to "residential_units_id,block_name,floor_label,unit_number",
        )))
        val unitCodes = unitRows.filter { it.isJsonObject }.associate { unit ->
            string(unit.asJsonObject, "residential_units_id") to unitCode(unit.asJsonObject)
        }
        val data = JsonArray()
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val role = string(source, "app_role").lowercase()
            if (residentsOnly && role != "resident") return@forEach
            data.add(JsonObject().apply {
                add("auth_user_id", source.get("auth_user_id") ?: JsonNull.INSTANCE)
                addProperty("display_name", string(source, "full_name", "CVPMS User"))
                addProperty("email", string(source, "email"))
                addProperty("phone", string(source, "phone"))
                addProperty("role", upper(role))
                addProperty("status", profileStatus(string(source, "account_status")))
                addProperty("created_at", string(source, "created_at"))
                val profileId = string(source, "profiles_id")
                addProperty("profiles_id", profileId)
                val accountMemberships = membershipRows.filter { membership ->
                    membership.isJsonObject && string(membership.asJsonObject, "profiles_id") == profileId
                }
                val linkedUnits = accountMemberships.mapNotNull { membership ->
                    val code = unitCodes[string(membership.asJsonObject, "residential_units_id")].orEmpty()
                    code.takeIf { it.isNotBlank() }
                }
                addProperty("units", linkedUnits.joinToString(", ").ifBlank { "Not assigned" })
                addProperty("unit", linkedUnits.joinToString(", ").ifBlank { "Not assigned" })
                addProperty("residential_units_id", accountMemberships.firstOrNull()?.asJsonObject?.let { string(it, "residential_units_id") }.orEmpty())
                addProperty("active_unit_count", accountMemberships.size)
            })
        }
        return success(data, "Accounts loaded.")
    }

    private suspend fun household(): JsonObject {
        val source = rpc("resident_get_household_overview")
        if (!source.isJsonObject) throw IOException("Household information is unavailable for this account.")
        val original = source.asJsonObject
        val units = asArray(original.get("units") ?: JsonNull.INSTANCE)
        val unitCodesById = units.mapNotNull { row ->
            if (!row.isJsonObject) return@mapNotNull null
            val unit = row.asJsonObject
            val unitId = householdResidentialUnitId(unit)
            if (unitId.isBlank()) null else unitId to string(unit, "unit_code")
        }.toMap()
        val members = JsonArray()
        asArray(original.get("members") ?: JsonNull.INSTANCE).forEach { row ->
            if (!row.isJsonObject) return@forEach
            val member = row.asJsonObject
            val memberUnitId = string(member, "residential_units_id")
            members.add(JsonObject().apply {
                add("auth_user_id", member.get("auth_user_id") ?: JsonNull.INSTANCE)
                add("profiles_id", member.get("profiles_id") ?: JsonNull.INSTANCE)
                add("residential_units_id", member.get("residential_units_id") ?: JsonNull.INSTANCE)
                addProperty("display_name", string(member, "display_name", "Resident"))
                addProperty("role", "Resident")
                addProperty("unit_code", unitCodesById[memberUnitId].orEmpty())
            })
        }
        val data = JsonObject().apply {
            add("units", original.get("units") ?: JsonArray())
            add("members", members)
        }
        return success(data, "Independent household accounts loaded.")
    }

    private suspend fun visitors(): JsonObject {
        val rows = asArray(select("visitor_records", mapOf(
            "select" to "visitor_records_id,visitor_pre_approvals_id,residential_units_id,visitor_name,visitor_phone,visitor_vehicle_no,entry_method,status,notes,residential_units!visitor_records_residential_units_id_fkey(block_name,floor_label,unit_number),visitor_record_check_ins!visitor_record_check_ins_visitor_records_id_fkey(checked_in_at),visitor_record_check_outs!visitor_record_check_outs_visitor_records_id_fkey(checked_out_at)",
        )))
        val data = JsonArray()
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val checkIn = firstObject(source.get("visitor_record_check_ins") ?: JsonNull.INSTANCE)
            val checkOut = firstObject(source.get("visitor_record_check_outs") ?: JsonNull.INSTANCE)
            val unit = objectOrNull(source, "residential_units")
            data.add(JsonObject().apply {
                add("id", source.get("visitor_records_id") ?: JsonNull.INSTANCE)
                add("residential_units_id", source.get("residential_units_id") ?: JsonNull.INSTANCE)
                addProperty("unit_code", unitCode(unit))
                addProperty("visitor_name", string(source, "visitor_name"))
                addProperty("visitor_phone", string(source, "visitor_phone"))
                addProperty("vehicle_plate", string(source, "visitor_vehicle_no"))
                addProperty("purpose", string(source, "notes"))
                addProperty("entry_method", string(source, "entry_method"))
                addProperty("status", if (string(source, "status") == "checked_in") "CHECKED_IN" else "CHECKED_OUT")
                addProperty("checked_in_at", checkIn?.let { string(it, "checked_in_at") }.orEmpty())
                addProperty("checked_out_at", checkOut?.let { string(it, "checked_out_at") }.orEmpty())
            })
        }
        return success(data, "Visitor records loaded.")
    }

    private suspend fun preApprovals(): JsonObject {
        val me = profileMe()
        val profileId = required(me, "profiles_id")
        val role = string(me, "role", "RESIDENT")
        val currentUserId = required(currentAuthUser(), "id")
        val query = mutableMapOf(
            "select" to "visitor_pre_approvals_id,residential_units_id,profiles_id,visitor_name,visitor_phone,visitor_vehicle_no,expected_at,expires_at,status,notes,created_at,updated_at,residential_units!visitor_pre_approvals_residential_units_id_fkey(block_name,floor_label,unit_number),visitor_passes!visitor_passes_visitor_pre_approvals_id_fkey(used_at,expires_at)",
            "order" to "created_at.desc",
        ).apply {
            putAll(preApprovalProfileFilter(role, profileId))
        }
        val rows = asArray(select("visitor_pre_approvals", query))
        val data = JsonArray()
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val id = string(source, "visitor_pre_approvals_id")
            val rawStatus = string(source, "status")
            val expiry = string(source, "expires_at")
            val pass = firstObject(source.get("visitor_passes") ?: JsonNull.INSTANCE)
            val used = pass?.get("used_at")?.takeUnless { it.isJsonNull } != null
            val expired = runCatching { OffsetDateTime.parse(expiry).isBefore(OffsetDateTime.now()) }.getOrDefault(false)
            val eligible = rawStatus == "approved" && !used && !expired
            val isOwner = string(source, "profiles_id") == profileId
            // QR plaintext is available only to the Resident who created this pass.
            val savedToken = if (isOwner && eligible) sessions.visitorPassToken(currentUserId, id) else null
            if (isOwner && !eligible) sessions.removeVisitorPassToken(currentUserId, id)
            data.add(JsonObject().apply {
                add("id", source.get("visitor_pre_approvals_id") ?: JsonNull.INSTANCE)
                add("residential_units_id", source.get("residential_units_id") ?: JsonNull.INSTANCE)
                addProperty("unit_code", unitCode(objectOrNull(source, "residential_units")))
                addProperty("visitor_name", string(source, "visitor_name"))
                addProperty("is_owner", isOwner)
                addProperty("visitor_phone", string(source, "visitor_phone"))
                addProperty("vehicle_plate", string(source, "visitor_vehicle_no"))
                addProperty("purpose", string(source, "notes"))
                addProperty("status", when {
                    rawStatus == "cancelled" -> "CANCELLED"
                    rawStatus == "rejected" -> "REJECTED"
                    expired -> "EXPIRED"
                    used -> "USED"
                    rawStatus == "approved" -> "ACTIVE"
                    else -> upper(rawStatus)
                })
                addProperty("expected_at", displayTimestamp(string(source, "expected_at")))
                addProperty("expires_at", displayTimestamp(expiry))
                addProperty("qr_available", isOwner && !savedToken.isNullOrBlank())
                addProperty("can_regenerate_qr", isOwner && eligible && savedToken.isNullOrBlank())
                if (!savedToken.isNullOrBlank()) addProperty("qr_payload", savedToken)
            })
        }
        return success(data, "Visitor passes loaded.")
    }

    private fun displayTimestamp(value: String): String = formatDeviceDateTime(value)


    private suspend fun parcels(): JsonObject {
        val me = profileMe()
        val currentProfileId = required(me, "profiles_id")
        val rows = asArray(select("parcels", mapOf(
            "select" to "parcels_id,residential_units_id,recipient_name_snapshot,courier_name,tracking_reference,description,status,received_at,notified_at,parcel_label,residential_units!parcels_residential_units_id_fkey(block_name,floor_label,unit_number),parcel_recipients!parcel_recipients_parcels_id_fkey(profiles_id),parcel_collections!parcel_collections_parcels_id_fkey(parcel_collections_id,parcel_collection_verifiers!parcel_collection_verifiers_parcel_collections_id_fkey(verified_at))",
            "order" to "received_at.desc",
        )))
        val shares = asArray(select("parcel_shares", mapOf(
            "select" to "parcel_shares_id,parcels_id,revoked_at,parcel_share_owners!parcel_share_owners_parcel_shares_id_fkey(profiles_id),parcel_share_recipients!parcel_share_recipients_parcel_shares_id_fkey(profiles_id)",
            "revoked_at" to "is.null",
        )))
        val data = JsonArray()
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val parcelId = string(source, "parcels_id")
            val recipient = firstObject(source.get("parcel_recipients") ?: JsonNull.INSTANCE)
            val ownerProfilesId = recipient?.let { string(it, "profiles_id") }.orEmpty()
            val parcelShares = shares.filter { it.isJsonObject && string(it.asJsonObject, "parcels_id") == parcelId }
            val shared = parcelShares.firstOrNull { item ->
                val delegate = firstObject(item.asJsonObject.get("parcel_share_recipients") ?: JsonNull.INSTANCE)
                delegate?.let { string(it, "profiles_id") == currentProfileId } == true
            } ?: parcelShares.firstOrNull { item ->
                val owner = firstObject(item.asJsonObject.get("parcel_share_owners") ?: JsonNull.INSTANCE)
                owner?.let { string(it, "profiles_id") == currentProfileId } == true
            }
            val sharedDelegate = shared?.asJsonObject?.let {
                firstObject(it.get("parcel_share_recipients") ?: JsonNull.INSTANCE)
            }
            val collection = firstObject(source.get("parcel_collections") ?: JsonNull.INSTANCE)
            val verifier = collection?.let {
                firstObject(it.get("parcel_collection_verifiers") ?: JsonNull.INSTANCE)
            }
            data.add(JsonObject().apply {
                add("id", source.get("parcels_id") ?: JsonNull.INSTANCE)
                add("residential_units_id", source.get("residential_units_id") ?: JsonNull.INSTANCE)
                addProperty("unit_code", unitCode(objectOrNull(source, "residential_units")))
                val recipientNameSnapshot = string(source, "recipient_name_snapshot")
                addProperty("recipient_name", if (ownerProfilesId.isBlank()) "Unassigned" else recipientNameSnapshot.ifBlank { "Resident" })
                addProperty("recipient_profiles_id", ownerProfilesId)
                addProperty("is_owner", ownerProfilesId == currentProfileId)
                addProperty("is_shared_with_me", sharedDelegate?.let { string(it, "profiles_id") == currentProfileId } == true)
                addProperty("share_id", shared?.asJsonObject?.let { string(it, "parcel_shares_id") } ?: "")
                addProperty("shared_with_profiles_id", sharedDelegate?.let { string(it, "profiles_id") }.orEmpty())
                addProperty("active_share_count", parcelShares.size)
                addProperty("parcel_label", string(source, "parcel_label"))
                addProperty("courier_company", string(source, "courier_name"))
                addProperty("tracking_number", string(source, "tracking_reference"))
                addProperty("description", string(source, "description"))
                val notifiedAt = string(source, "notified_at")
                addProperty("notification_status", parcelNotificationStatus(ownerProfilesId.isNotBlank(), notifiedAt))
                addProperty("notification_created_at", notifiedAt)
                addProperty("access_type", when {
                    ownerProfilesId == currentProfileId -> "OWNER"
                    sharedDelegate?.let { string(it, "profiles_id") == currentProfileId } == true -> "DELEGATE"
                    ownerProfilesId.isBlank() -> "UNASSIGNED"
                    else -> "STAFF"
                })
                addProperty("status", when (string(source, "status")) {
                    "notified", "received" -> "AWAITING_COLLECTION"
                    else -> upper(string(source, "status"))
                })
                addProperty("received_at", string(source, "received_at"))
                addProperty("collected_at", verifier?.let { string(it, "verified_at") }.orEmpty())
            })
        }
        return success(data, "Parcel records loaded.")
    }

    private suspend fun collections(): JsonObject {
        val role = string(profileMe(), "role", "RESIDENT")
        val data = JsonArray()
        if (role == "GUARD") {
            val rows = asArray(select("parcels", mapOf(
                "select" to "parcels_id,residential_units_id,recipient_name_snapshot,parcel_label,courier_name,tracking_reference,description,status,received_at,residential_units!parcels_residential_units_id_fkey(block_name,floor_label,unit_number),parcel_recipients!parcel_recipients_parcels_id_fkey(profiles_id)",
                "status" to "in.(received,notified)",
                "order" to "received_at.asc",
            )))
            rows.forEach { row ->
                if (!row.isJsonObject) return@forEach
                val source = row.asJsonObject
                val owner = firstObject(source.get("parcel_recipients") ?: JsonNull.INSTANCE)
                if (owner == null) return@forEach
                val unit = objectOrNull(source, "residential_units")
                data.add(JsonObject().apply {
                    add("id", source.get("parcels_id") ?: JsonNull.INSTANCE)
                    add("parcels_id", source.get("parcels_id") ?: JsonNull.INSTANCE)
                    add("recipient_profiles_id", owner.get("profiles_id") ?: JsonNull.INSTANCE)
                    addProperty("unit_code", unitCode(unit))
                    addProperty("recipient_name", string(source, "recipient_name_snapshot").ifBlank { "Resident" })
                    addProperty("parcel_label", string(source, "parcel_label"))
                    addProperty("courier_company", string(source, "courier_name"))
                    addProperty("tracking_number", string(source, "tracking_reference"))
                    addProperty("description", string(source, "description"))
                    addProperty("collected_at", "")
                    addProperty("received_at", string(source, "received_at"))
                    addProperty("status", "AWAITING_COLLECTION")
                })
            }
            return success(data, "Parcels awaiting secure handover loaded.")
        }
        val rows = asArray(select("parcel_collections", mapOf(
            "select" to "parcel_collections_id,parcels_id,parcels!parcel_collections_parcels_id_fkey(parcels_id,residential_units_id,recipient_name_snapshot,parcel_label,courier_name,tracking_reference,description,residential_units!parcels_residential_units_id_fkey(block_name,floor_label,unit_number)),parcel_collection_verifiers!parcel_collection_verifiers_parcel_collections_id_fkey(verified_at)",
        )))
        rows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val parcel = objectOrNull(source, "parcels")
            val verifier = firstObject(source.get("parcel_collection_verifiers") ?: JsonNull.INSTANCE)
            data.add(JsonObject().apply {
                add("id", source.get("parcel_collections_id") ?: JsonNull.INSTANCE)
                add("parcels_id", parcel?.get("parcels_id") ?: JsonNull.INSTANCE)
                addProperty("unit_code", unitCode(parcel?.let { objectOrNull(it, "residential_units") }))
                addProperty("recipient_name", string(parcel ?: JsonObject(), "recipient_name_snapshot"))
                addProperty("parcel_label", string(parcel ?: JsonObject(), "parcel_label"))
                addProperty("courier_company", string(parcel ?: JsonObject(), "courier_name"))
                addProperty("tracking_number", string(parcel ?: JsonObject(), "tracking_reference"))
                addProperty("description", string(parcel ?: JsonObject(), "description"))
                addProperty("collected_at", verifier?.let { string(it, "verified_at") }.orEmpty())
                addProperty("status", "COLLECTED")
            })
        }
        return success(data, "Parcel collection history loaded.")
    }

    private suspend fun notifications(): JsonObject {
        val profileId = required(profileMe(), "profiles_id")
        val parcelRows = asArray(select("parcel_notifications", mapOf(
            "select" to "parcel_notifications_id,parcels_id,profiles_id,notification_type,title,message,read_at,created_at,parcels!parcel_notifications_parcels_id_fkey(parcels_id,recipient_name_snapshot,courier_name)",
            "profiles_id" to "eq.$profileId",
            "order" to "created_at.desc",
        )))
        val userRows = asArray(select("user_notifications", mapOf(
            "select" to "*",
            "order" to "created_at.desc",
        )))
        val combined = mutableListOf<Pair<String, JsonObject>>()
        parcelRows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val createdAt = string(source, "created_at")
            combined += createdAt to JsonObject().apply {
                add("id", source.get("parcel_notifications_id") ?: JsonNull.INSTANCE)
                add("parcels_id", source.get("parcels_id") ?: JsonNull.INSTANCE)
                add("related_entity_id", source.get("parcels_id") ?: JsonNull.INSTANCE)
                addProperty("notification_type", string(source, "notification_type", "parcel_notification"))
                addProperty("source", "PARCEL")
                addProperty("title", string(source, "title"))
                addProperty("message", string(source, "message"))
                addProperty("status", if (source.get("read_at")?.isJsonNull == false) "READ" else "UNREAD")
                addProperty("created_at", displayTimestamp(createdAt))
            }
        }
        userRows.forEach { row ->
            if (!row.isJsonObject) return@forEach
            val source = row.asJsonObject
            val createdAt = string(source, "created_at")
            combined += createdAt to JsonObject().apply {
                add("id", source.get("user_notifications_id") ?: JsonNull.INSTANCE)
                add("parcels_id", JsonNull.INSTANCE)
                add("related_entity_id", source.get("related_entity_id") ?: JsonNull.INSTANCE)
                addProperty("notification_type", string(source, "notification_type"))
                addProperty("source", "USER")
                addProperty("title", string(source, "title"))
                addProperty("message", string(source, "message"))
                addProperty("status", if (source.get("read_at")?.isJsonNull == false) "READ" else "UNREAD")
                addProperty("created_at", displayTimestamp(createdAt))
            }
        }
        val data = JsonArray()
        combined.sortedByDescending { it.first }.forEach { data.add(it.second) }
        return success(data, "In-app notifications loaded.")
    }

    suspend fun parcelShares(parcelId: String): JsonArray {
        val result = rpc("resident_list_parcel_shares", rpcArgs("p_parcels_id" to parcelId))
        return asArray(result)
    }

    suspend fun parcelCollectors(parcelId: String): JsonArray {
        return asArray(rpc("guard_list_parcel_collectors", rpcArgs("p_parcels_id" to parcelId)))
    }

    suspend fun unitResidents(unitId: String): JsonArray =
        asArray(rpc("guard_list_unit_residents", rpcArgs("p_residential_units_id" to unitId)))

    /**
     * Returns only the names that the current role is already permitted to see:
     * Admin uses RLS-protected membership/profile reads; Guard uses the
     * role-checked gate RPC; Resident uses their own household overview.
     */
    suspend fun unitResidentsForDetails(unitId: String): JsonArray {
        val me = profileMe()
        return when (string(me, "role", "RESIDENT")) {
            "ADMIN" -> {
                val membershipRows = asArray(select("unit_memberships", mapOf(
                    "select" to "profiles_id",
                    "residential_units_id" to "eq.$unitId",
                    "is_active" to "eq.true",
                )))
                val memberProfileIds = membershipRows.mapNotNull { row ->
                    if (row.isJsonObject) string(row.asJsonObject, "profiles_id").takeIf { it.isNotBlank() } else null
                }.distinct()
                if (memberProfileIds.isEmpty()) JsonArray()
                else {
                    val profiles = asArray(select("profiles", mapOf(
                        "select" to "profiles_id,id,full_name",
                        "profiles_id" to "in.(${memberProfileIds.joinToString(",")})",
                        "app_role" to "eq.resident",
                        "account_status" to "eq.active",
                    )))
                    JsonArray().apply {
                        profiles.forEach { row ->
                            if (row.isJsonObject) add(JsonObject().apply {
                                add("auth_user_id", row.asJsonObject.get("id") ?: JsonNull.INSTANCE)
                                add("profiles_id", row.asJsonObject.get("profiles_id") ?: JsonNull.INSTANCE)
                                addProperty("display_name", string(row.asJsonObject, "full_name", "Resident"))
                                addProperty("is_current_user", false)
                            })
                        }
                    }
                }
            }
            "GUARD" -> JsonArray().apply {
                unitResidents(unitId).forEach { row ->
                    if (row.isJsonObject) add(row.asJsonObject.deepCopy().apply {
                        if (!has("display_name")) addProperty("display_name", string(this, "full_name", "Resident"))
                        addProperty("is_current_user", false)
                    })
                }
            }
            "RESIDENT" -> {
                val overview = household().getAsJsonObject("data")
                    ?: throw IOException("Household information is unavailable for this account.")
                val units = asArray(overview.get("units") ?: JsonNull.INSTANCE)
                val belongsToUnit = units.any { row ->
                    row.isJsonObject && householdResidentialUnitId(row.asJsonObject) == unitId
                }
                if (!belongsToUnit) throw IOException("You do not have access to this Unit's household details.")

                val userId = string(currentAuthUser(), "id")
                val profileId = required(me, "profiles_id")
                JsonArray().apply {
                    add(JsonObject().apply {
                        addProperty("auth_user_id", userId)
                        addProperty("profiles_id", profileId)
                        addProperty("display_name", string(me, "display_name", "You"))
                        addProperty("is_current_user", true)
                    })
                    asArray(overview.get("members") ?: JsonNull.INSTANCE)
                        .filter { row -> row.isJsonObject && string(row.asJsonObject, "residential_units_id") == unitId }
                        .forEach { row ->
                            val member = row.asJsonObject
                            add(JsonObject().apply {
                                add("auth_user_id", member.get("auth_user_id") ?: JsonNull.INSTANCE)
                                add("profiles_id", member.get("profiles_id") ?: JsonNull.INSTANCE)
                                addProperty("display_name", string(member, "display_name", "Resident"))
                                addProperty("is_current_user", false)
                            })
                        }
                }
            }
            else -> throw IOException("The current account role cannot view household details.")
        }
    }


    suspend fun registerDeviceToken(token: String) {
        updateDeviceToken("register", token)
    }

    suspend fun unregisterDeviceToken(token: String) {
        updateDeviceToken("unregister", token)
    }

    private suspend fun updateDeviceToken(action: String, token: String) {
        require(token.isNotBlank()) { "The Firebase device token is missing." }
        val payload = JsonObject().apply {
            addProperty("action", action)
            addProperty("token", token)
        }
        val response = authenticated { auth -> api.updateFcmDeviceToken(apiKey, auth, payload) }
        body(response)
    }

    suspend fun get(path: String, query: Map<String, String> = emptyMap()): JsonObject {
        ensureConfigured()
        return when (path.trim('/')) {
            "auth/me" -> success(profileMe(), "Profile loaded.")
            "dashboard/summary" -> dashboard()
            "admin/accounts" -> accounts(residentsOnly = false)
            "residents" -> accounts(residentsOnly = true)
            "units" -> units()
            "household/overview" -> household()
            "visitors" -> visitors()
            "visitor-pre-approvals" -> preApprovals()
            "parcels" -> parcels()
            "parcel-collections", "collections" -> collections()
            "admin/notifications", "notifications" -> notifications()
            else -> if (path.trim('/').matches(Regex("units/[^/]+/access-key"))) {
                val unitId = path.trim('/').split('/')[1]
                val key = rpc("admin_get_unit_access_key", rpcArgs("p_residential_units_id" to unitId))
                success(JsonObject().apply { addProperty("unit_access_key", key.asString) }, "Unit Access Key loaded.")
            } else if (path.trim('/').matches(Regex("parcels/[^/]+/shares"))) {
                val parcelId = path.trim('/').split('/')[1]
                success(parcelShares(parcelId), "Parcel shares loaded.")
            } else throw IllegalArgumentException("Unsupported CVPMS request: GET $path")
        }
    }

    private fun required(obj: JsonObject, name: String): String = string(obj, name).trim().also {
        require(it.isNotBlank()) { "Please provide $name." }
    }

    /** Optional database text columns receive SQL NULL, never an empty/whitespace string. */
    private fun optionalText(obj: JsonObject, name: String): String? =
        string(obj, name).trim().takeIf { it.isNotEmpty() }

    private fun rpcArgs(vararg pairs: Pair<String, String?>): JsonObject = JsonObject().apply {
        // Keep null-valued keys in the JSON body. PostgREST distinguishes an explicit null
        // from an omitted argument when resolving a named RPC signature.
        pairs.forEach { (key, value) -> if (value == null) add(key, JsonNull.INSTANCE) else addProperty(key, value) }
    }

    private fun resultId(value: JsonElement): String = when {
        value.isJsonPrimitive -> value.asString
        value.isJsonObject -> string(value.asJsonObject, "id")
        value.isJsonArray -> firstObject(value)?.let { string(it, "id") }.orEmpty()
        else -> ""
    }

    private fun pathUuid(path: String, marker: String): String {
        val prefix = marker.trim('/').split('/')
        val parts = path.trim('/').split('/')
        val index = parts.indexOfFirst { it == prefix.last() }
        return parts.getOrNull(index + 1)?.takeIf { it.isNotBlank() }
            ?: throw IllegalArgumentException("The record ID is missing from this action.")
    }

    private suspend fun setUserAccess(userId: String, role: String, status: String) {
        rpc("admin_set_user_access", rpcArgs(
            "p_user_id" to userId,
            "p_role" to role.lowercase(),
            "p_status" to status.lowercase(),
        ))
    }

    suspend fun post(path: String, payload: JsonObject = JsonObject()): JsonObject {
        ensureConfigured()
        val clean = path.trim('/')
        return when {
            clean == "auth/register" -> {
                val request = payload.deepCopy().apply { addProperty("action", "register") }
                body(api.residentRegistration(apiKey, null, request))
            }
            clean == "auth/resolve-unit" -> {
                val request = payload.deepCopy().apply { addProperty("action", "resolve_unit") }
                body(api.residentRegistration(apiKey, null, request))
            }
            clean == "resident/change-unit" -> {
                val request = payload.deepCopy().apply { addProperty("action", "change_unit") }
                val response = authenticated { auth -> api.residentRegistration(apiKey, auth, request) }
                body(response)
            }
            clean == "auth/login" -> {
                val response = body(api.token(apiKey, "password", rpcArgs(
                    "email" to required(payload, "email").lowercase(),
                    "password" to required(payload, "password"),
                )))
                val access = required(response, "access_token")
                val refresh = required(response, "refresh_token")
                sessions.save(access, refresh)
                success(JsonObject().apply {
                    addProperty("access", access)
                    addProperty("refresh", refresh)
                }, "Signed in.")
            }
            clean == "auth/logout" -> {
                val current = sessions.accessToken()
                if (!current.isNullOrBlank()) {
                    val response = authenticated { auth -> api.signOut(apiKey, auth) }
                    if (!response.isSuccessful) throw HttpException(response)
                }
                sessions.clear()
                success(message = "Signed out.")
            }
            clean == "units" -> {
                val result = rpc("admin_create_unit_with_generated_key", rpcArgs(
                    "p_block_name" to required(payload, "block"),
                    "p_unit_number" to required(payload, "unit_number"),
                    "p_floor_label" to optionalText(payload, "floor_label"),
                ))
                val row = firstObject(result) ?: throw IOException("The Unit was not created.")
                success(JsonObject().apply {
                    add("id", row.get("residential_units_id") ?: JsonNull.INSTANCE)
                    add("unit_access_key", row.get("unit_access_key") ?: JsonNull.INSTANCE)
                }, "Residential unit created. The current Unit Access Key can be shown again from Unit Management.")
            }
            clean.matches(Regex("units/[^/]+/rotate-key")) -> {
                val unitId = clean.split('/')[1]
                val key = rpc("admin_rotate_unit_access_key", rpcArgs("p_residential_units_id" to unitId))
                success(JsonObject().apply { addProperty("unit_access_key", key.asString) },
                    "Unit Access Key rotated. The previous key is invalid; reveal the new key from Unit Management whenever needed.")
            }
            clean.matches(Regex("units/[^/]+/revoke-key")) -> {
                val unitId = clean.split('/')[1]
                rpc("admin_revoke_unit_access_key", rpcArgs("p_residential_units_id" to unitId))
                success(message = "Unit Access Key revoked. Existing Unit memberships remain active.")
            }
            clean == "visitors" -> {
                val result = rpc("guard_register_walk_in", rpcArgs(
                    "p_residential_units_id" to required(payload, "residential_units_id"),
                    "p_visitor_name" to required(payload, "visitor_name"),
                    "p_visitor_phone" to optionalText(payload, "visitor_phone"),
                    "p_vehicle_no" to optionalText(payload, "vehicle_plate"),
                    "p_notes" to listOfNotNull(optionalText(payload, "purpose"), optionalText(payload, "condition_notes")).joinToString(" | ").takeIf { it.isNotBlank() },
                ))
                success(JsonObject().apply { add("id", result) }, "Walk-in visitor checked in.")
            }
            clean == "visitor-passes/validate" -> {
                val result = rpc("guard_validate_visitor_qr", rpcArgs("p_qr_token" to required(payload, "token")))
                success(JsonObject().apply { add("visitor_records_id", result) }, "QR pass accepted. Visitor checked in.")
            }
            clean == "visitor-pre-approvals" -> {
                // Resolve the current Resident's own active Unit; never ask users to enter UUIDs.
                val me = currentAuthUser()
                val userId = required(me, "id")
                val profileId = required(profileMe(), "profiles_id")
                val activeUnits = asArray(select("unit_memberships", mapOf(
                    "select" to "residential_units_id",
                    "profiles_id" to "eq.$profileId",
                    "is_active" to "eq.true",
                ))).mapNotNull { row ->
                    if (row.isJsonObject) string(row.asJsonObject, "residential_units_id").takeIf { it.isNotBlank() } else null
                }.distinct()
                if (activeUnits.size != 1) {
                    throw IOException("Your account must have exactly one active Unit to create a visitor pass.")
                }
                val result = rpc("resident_create_visitor_preapproval", rpcArgs(
                    "p_residential_units_id" to activeUnits.single(),
                    "p_visitor_name" to required(payload, "visitor_name"),
                    "p_expected_at" to required(payload, "expected_at"),
                    "p_expires_at" to required(payload, "expires_at"),
                    "p_visitor_phone" to optionalText(payload, "visitor_phone"),
                    "p_vehicle_no" to optionalText(payload, "vehicle_plate"),
                    "p_notes" to optionalText(payload, "purpose"),
                ))
                val row = firstObject(result) ?: throw IOException("Visitor pass was not created.")
                val preapprovalId = string(row, "visitor_pre_approvals_id")
                val qrToken = string(row, "qr_token")
                sessions.saveVisitorPassToken(userId, preapprovalId, qrToken)
                success(JsonObject().apply {
                    add("id", row.get("visitor_pre_approvals_id") ?: JsonNull.INSTANCE)
                    add("pass_payload", row.get("qr_token") ?: JsonNull.INSTANCE)
                    add("visitor_name", payload.get("visitor_name") ?: JsonNull.INSTANCE)
                    add("expires_at", row.get("qr_expires_at") ?: JsonNull.INSTANCE)
                }, "Visitor pass created. Show the QR code to your visitor.")
            }
            clean.matches(Regex("visitor-pre-approvals/[^/]+/regenerate")) -> {
                val preapprovalId = clean.split('/')[1]
                val userId = required(currentAuthUser(), "id")
                val result = rpc("resident_regenerate_visitor_pass", rpcArgs("p_visitor_pre_approvals_id" to preapprovalId))
                val row = firstObject(result) ?: throw IOException("A replacement QR pass was not issued.")
                val qrToken = string(row, "qr_token")
                sessions.saveVisitorPassToken(userId, preapprovalId, qrToken)
                success(JsonObject().apply {
                    add("id", row.get("visitor_pre_approvals_id") ?: JsonNull.INSTANCE)
                    add("pass_payload", row.get("qr_token") ?: JsonNull.INSTANCE)
                    add("visitor_name", JsonNull.INSTANCE)
                    add("expires_at", row.get("qr_expires_at") ?: JsonNull.INSTANCE)
                }, "A new QR pass was issued. The previous QR code is now invalid.")
            }
            clean.matches(Regex("visitor-pre-approvals/[^/]+/cancel")) -> {
                val preapprovalId = clean.split('/')[1]
                rpc("resident_cancel_visitor_preapproval", rpcArgs("p_visitor_pre_approvals_id" to preapprovalId))
                val userId = required(currentAuthUser(), "id")
                sessions.removeVisitorPassToken(userId, preapprovalId)
                success(message = "Visitor pass cancelled.")
            }
            clean.matches(Regex("visitors/[^/]+/check-out")) -> {
                val recordId = clean.split('/')[1]
                rpc("guard_check_out_visitor", rpcArgs("p_visitor_records_id" to recordId))
                success(message = "Visitor checked out.")
            }
            clean == "parcels" -> {
                val notes = listOfNotNull(optionalText(payload, "description"), optionalText(payload, "condition_notes")).joinToString(" | ").takeIf { it.isNotBlank() }
                val result = rpc("guard_register_parcel_for_resident", rpcArgs(
                    "p_residential_units_id" to required(payload, "residential_units_id"),
                    "p_recipient_profiles_id" to optionalText(payload, "recipient_profiles_id"),
                    "p_courier_name" to optionalText(payload, "courier_company"),
                    "p_tracking_reference" to optionalText(payload, "tracking_number"),
                    "p_description" to notes,
                    "p_parcel_label" to optionalText(payload, "parcel_label"),
                ))
                val row = firstObject(result) ?: throw IOException("Parcel was not registered.")
                val assignedToResident = string(payload, "recipient_profiles_id").isNotBlank()
                success(JsonObject().apply {
                    add("parcels_id", row.get("parcels_id") ?: JsonNull.INSTANCE)
                    add("collection_otp", row.get("collection_otp") ?: JsonNull.INSTANCE)
                    add("otp_expires_at", row.get("otp_expires_at") ?: JsonNull.INSTANCE)
                }, if (assignedToResident) {
                    "Parcel registered. The selected Owner has been notified and can generate their personal collection code in My Parcels."
                } else {
                    "Parcel registered as unassigned. It remains in the Guard queue; assign it to a Resident to notify them to generate their own collection code in My Parcels."
                })
            }
            clean.matches(Regex("parcels/[^/]+/verify-collection")) -> {
                val parcelId = clean.split('/')[1]
                val result = rpc("guard_verify_parcel_collection_otp", rpcArgs(
                    "p_parcels_id" to parcelId,
                    "p_collector_profiles_id" to required(payload, "collector_profiles_id"),
                    "p_otp" to required(payload, "code"),
                ))
                if (result.isJsonNull) failure("Incorrect OTP. The failed attempt has been recorded; repeated failures will temporarily lock verification.")
                else success(JsonObject().apply {
                    add("collection_id", result)
                }, "OTP verified. Parcel collection completed.")
            }
            clean.matches(Regex("parcels/[^/]+/assign-owner")) -> {
                val parcelId = clean.split('/')[1]
                rpc("guard_assign_parcel_owner", rpcArgs(
                    "p_parcels_id" to parcelId,
                    "p_recipient_profiles_id" to required(payload, "recipient_profiles_id"),
                ))
                success(message = "Parcel assigned. The selected Resident has been notified and can generate their personal collection code in My Parcels.")
            }
            clean.matches(Regex("parcels/[^/]+/generate-otp")) -> {
                val parcelId = clean.split('/')[1]
                val result = rpc("resident_generate_parcel_collection_otp", rpcArgs("p_parcels_id" to parcelId))
                val row = firstObject(result) ?: throw IOException("Your personal collection code could not be generated.")
                success(JsonObject().apply {
                    add("collection_otp", row.get("collection_otp") ?: JsonNull.INSTANCE)
                    add("otp_expires_at", row.get("otp_expires_at") ?: JsonNull.INSTANCE)
                }, "Your personal collection code is ready. Show it only to the Guard when collecting this parcel.")
            }
            clean == "parcel-shares" -> {
                val result = rpc("resident_share_parcel", rpcArgs(
                    "p_parcels_id" to required(payload, "parcels_id"),
                    "p_shared_with_profiles_id" to required(payload, "shared_with_profiles_id"),
                ))
                val row = firstObject(result) ?: throw IOException("Parcel sharing was not completed.")
                success(JsonObject().apply {
                    add("share_id", row.get("share_id") ?: JsonNull.INSTANCE)
                }, "Parcel shared. The selected Resident has been notified and can generate their own collection code in Shared With Me.")
            }
            clean.matches(Regex("parcel-shares/[^/]+/revoke")) -> {
                rpc("resident_revoke_parcel_share", rpcArgs("p_parcel_shares_id" to clean.split('/')[1]))
                success(message = "Parcel sharing and its unused delegate OTP have been revoked.")
            }
            clean.matches(Regex("notifications/(user|parcel)/[^/]+/read")) -> {
                val parts = clean.split('/')
                val table = if (parts[1] == "user") "user_notifications" else "parcel_notifications"
                val notificationId = parts[2]
                val userId = required(currentAuthUser(), "id")
                val profileId = required(profileMe(), "profiles_id")
                val update = JsonObject().apply { addProperty("read_at", Instant.now().toString()) }
                val filters = if (parts[1] == "user") {
                    mapOf(
                        "user_notifications_id" to "eq.$notificationId",
                        "id" to "eq.$userId",
                        "read_at" to "is.null",
                    )
                } else {
                    mapOf(
                        "parcel_notifications_id" to "eq.$notificationId",
                        "profiles_id" to "eq.$profileId",
                        "read_at" to "is.null",
                    )
                }
                val response = authenticated { auth ->
                    api.patch(table, filters, apiKey, auth, "return=minimal", update)
                }
                if (!response.isSuccessful) throw HttpException(response)
                success(message = "Notification marked as read.")
            }
            clean == "notifications/read-all" -> {
                val userId = required(currentAuthUser(), "id")
                val profileId = required(profileMe(), "profiles_id")
                val update = JsonObject().apply { addProperty("read_at", Instant.now().toString()) }
                listOf("parcel_notifications", "user_notifications").forEach { table ->
                    val filters = if (table == "user_notifications") {
                        mapOf("id" to "eq.$userId", "read_at" to "is.null")
                    } else {
                        mapOf("profiles_id" to "eq.$profileId", "read_at" to "is.null")
                    }
                    val response = authenticated { auth ->
                        api.patch(table, filters, apiKey, auth, "return=minimal", update)
                    }
                    if (!response.isSuccessful) throw HttpException(response)
                }
                success(message = "Notifications marked as read.")
            }
            clean.matches(Regex("residents/[^/]+/remove-from-unit")) -> {
                val parts = clean.split('/')
                val authUserId = parts[1]
                val unitId = required(payload, "residential_units_id")
                val profileRows = asArray(select("profiles", mapOf(
                    "select" to "profiles_id",
                    "id" to "eq.$authUserId",
                )))
                val profileId = profileRows.firstOrNull()?.takeIf { it.isJsonObject }
                    ?.let { string(it.asJsonObject, "profiles_id") }
                    .orEmpty()
                if (profileId.isBlank()) throw IOException("Resident Profile was not found.")
                val result = rpc("admin_remove_resident_from_unit", rpcArgs(
                    "p_profiles_id" to profileId,
                    "p_residential_units_id" to unitId,
                ))
                if (!result.isJsonObject) throw IOException("Resident Unit removal returned an invalid response.")
                success(
                    result.asJsonObject,
                    "Resident removed from the Unit. Pending parcels returned to staff; shares and unused OTPs revoked.",
                )
            }
            clean.matches(Regex("admin/accounts/[^/]+/approval")) -> {
                val action = string(payload, "action")
                if (action == "approve_guard") {
                    val userId = clean.split('/')[2]
                    setUserAccess(userId, "guard", "active")
                    success(message = "Guard account activated.")
                } else {
                    throw IllegalArgumentException("Resident registration is automatic after a valid Unit Access Key. No Resident approval is required.")
                }
            }
            clean.matches(Regex("admin/accounts/[^/]+/status")) -> {
                val userId = clean.split('/')[2]
                val current = string(payload, "action")
                val role = string(payload, "role", "resident").lowercase()
                val status = if (current == "deactivate") "suspended" else "active"
                setUserAccess(userId, role, status)
                success(message = if (status == "active") "Account reactivated." else "Account suspended.")
            }
            clean == "auth/change-password" -> {
                val request = payload.deepCopy().apply { addProperty("action", "change_password") }
                val response = authenticated { auth -> api.residentRegistration(apiKey, auth, request) }
                val result = body(response)
                val session = result.getAsJsonObject("data")
                val access = string(session, "access")
                val refresh = string(session, "refresh")
                if (result.get("success")?.asBoolean == true && access.isNotBlank() && refresh.isNotBlank()) {
                    sessions.save(access, refresh)
                }
                result
            }
            else -> throw IllegalArgumentException("This action is not available in the Supabase backend: POST $path")
        }
    }


    suspend fun patch(path: String, payload: JsonObject): JsonObject {
        ensureConfigured()
        val clean = path.trim('/')
        return when {
            clean.matches(Regex("units/[^/]+")) -> {
                val unitId = clean.split('/')[1]
                val unitArgs = rpcArgs(
                    "p_residential_units_id" to unitId,
                    "p_block_name" to required(payload, "block"),
                    "p_unit_number" to required(payload, "unit_number"),
                    "p_floor_label" to optionalText(payload, "floor_label"),
                ).apply { addProperty("p_is_active", string(payload, "status").equals("ACTIVE", true)) }
                val result = rpc("admin_update_unit", unitArgs)
                success(result, "Unit updated.")
            }
            clean == "auth/me" -> {
                val me = currentAuthUser()
                val userId = required(me, "id")
                val update = JsonObject().apply {
                    if (payload.has("display_name")) addProperty("full_name", required(payload, "display_name"))
                    if (payload.has("phone")) {
                        val phone = optionalText(payload, "phone")
                        if (phone == null) add("phone", JsonNull.INSTANCE) else addProperty("phone", phone)
                    }
                }
                val response = authenticated { auth ->
                    api.patch("profiles", mapOf("id" to "eq.$userId"), apiKey, auth, "return=minimal", update)
                }
                if (!response.isSuccessful) throw HttpException(response)
                success(message = "Profile updated.")
            }
            else -> throw IllegalArgumentException("This edit is not available in the Supabase backend: PATCH $path")
        }
    }
}

internal fun householdResidentialUnitId(unit: JsonObject): String =
    runCatching {
        unit.get("residential_units_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    }.getOrDefault("")

/**
 * A parcel is notified only when it has an Owner and the canonical notified_at
 * timestamp was written by the receiving or assignment workflow.
 */
internal fun parcelNotificationStatus(hasRecipient: Boolean, notifiedAt: String?): String =
    if (hasRecipient && !notifiedAt.isNullOrBlank()) "IN_APP" else "NOT_SENT"

/** Admin can inspect the community list; Residents and other roles stay owner-scoped. */
internal fun preApprovalProfileFilter(role: String, profileId: String): Map<String, String> =
    if (role.equals("ADMIN", ignoreCase = true)) emptyMap()
    else mapOf("profiles_id" to "eq.$profileId")

fun jsonObject(vararg pairs: Pair<String, String>): JsonObject = JsonObject().apply {
    pairs.forEach { (key, value) -> addProperty(key, value) }
}
