package com.example.cvpms.ui.screens

import com.google.gson.JsonNull
import com.google.gson.JsonObject

/** Input metadata shared by feature route forms and their dialog components. */
internal data class FieldSpec(
    val key: String,
    val label: String,
    val initial: String = "",
    val secret: Boolean = false,
    val required: Boolean = true,
)

internal fun detailsRecordKey(route: String, item: JsonObject): String {
    val key = if (route in setOf("accounts", "residents")) "auth_user_id" else "id"
    return item.get(key)?.takeUnless { it.isJsonNull }?.let {
        runCatching { it.asString }.getOrDefault("")
    }.orEmpty()
}

internal fun isDetailsRecordExpanded(route: String, item: JsonObject, expandedKey: String): Boolean {
    val key = detailsRecordKey(route, item)
    return key.isNotBlank() && key == expandedKey
}

internal fun toggleDetailsRecordKey(route: String, item: JsonObject, expandedKey: String): String {
    val key = detailsRecordKey(route, item)
    if (key.isBlank()) return expandedKey
    return if (key == expandedKey) "" else key
}

internal fun canSubmitForm(fields: List<FieldSpec>, values: Map<String, String>): Boolean =
    fields.filter { it.required }.all { values[it.key]?.isNotBlank() == true }

internal fun buildFormPayload(fields: List<FieldSpec>, values: Map<String, String>): JsonObject =
    JsonObject().apply {
        fields.forEach { field ->
            val value = values[field.key]?.trim().orEmpty()
            when {
                value.isNotBlank() -> addProperty(field.key, value)
                !field.required -> add(field.key, JsonNull.INSTANCE)
            }
        }
    }
