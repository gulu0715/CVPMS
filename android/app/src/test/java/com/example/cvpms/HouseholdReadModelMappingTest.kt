package com.example.cvpms

import com.example.cvpms.core.network.householdResidentialUnitId
import com.google.gson.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class HouseholdReadModelMappingTest {
    @Test
    fun readsTheCanonicalResidentialUnitForeignKey() {
        val unit = JsonObject().apply {
            addProperty("residential_units_id", "unit-123")
            addProperty("unit_code", "MAPLE / F1 / U1")
        }

        assertEquals("unit-123", householdResidentialUnitId(unit))
    }

    @Test
    fun doesNotTreatRetiredGenericIdAsAUnitForeignKey() {
        val oldShape = JsonObject().apply {
            addProperty("id", "legacy-unit-123")
        }

        assertEquals("", householdResidentialUnitId(oldShape))
    }
}
