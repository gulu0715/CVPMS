package com.example.cvpms.core.network

import com.google.gson.JsonElement
import com.google.gson.JsonObject
import retrofit2.Response
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.Header
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Path
import retrofit2.http.Query
import retrofit2.http.QueryMap

/** Direct Supabase Auth + PostgREST transport. Only the publishable key is used by this app. */
interface SupabaseApi {
    @POST("functions/v1/cvpms-device-token")
    suspend fun updateFcmDeviceToken(
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
        @Body body: JsonObject,
    ): Response<JsonObject>

    @POST("functions/v1/resident-registration")
    suspend fun residentRegistration(
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String?,
        @Body body: JsonObject,
    ): Response<JsonObject>

    @POST("auth/v1/signup")
    suspend fun signUp(
        @Header("apikey") apiKey: String,
        @Body body: JsonObject,
    ): Response<JsonObject>

    @POST("auth/v1/token")
    suspend fun token(
        @Header("apikey") apiKey: String,
        @Query("grant_type") grantType: String,
        @Body body: JsonObject,
    ): Response<JsonObject>

    @POST("auth/v1/logout")
    suspend fun signOut(
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
    ): Response<Unit>

    @GET("auth/v1/user")
    suspend fun authUser(
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
    ): Response<JsonObject>

    @PUT("auth/v1/user")
    suspend fun updateAuthUser(
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
        @Body body: JsonObject,
    ): Response<JsonObject>

    @GET("rest/v1/{table}")
    suspend fun select(
        @Path("table") table: String,
        @QueryMap(encoded = true) query: Map<String, String>,
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
    ): Response<JsonElement>

    @POST("rest/v1/rpc/{function}")
    suspend fun rpc(
        @Path("function") function: String,
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
        @Body body: JsonObject,
    ): Response<JsonElement>

    @PATCH("rest/v1/{table}")
    suspend fun patch(
        @Path("table") table: String,
        @QueryMap(encoded = true) query: Map<String, String>,
        @Header("apikey") apiKey: String,
        @Header("Authorization") authorization: String,
        @Header("Prefer") prefer: String = "return=minimal",
        @Body body: JsonObject,
    ): Response<JsonElement>
}
