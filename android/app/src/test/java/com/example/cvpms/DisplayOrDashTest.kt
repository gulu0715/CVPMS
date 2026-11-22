package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Test

class DisplayOrDashTest {
    @Test
    fun usesDashForNullAndEmptyDisplayValues() {
        assertEquals("-", displayOrDash(null))
        assertEquals("-", displayOrDash(""))
        assertEquals("-", displayOrDash("   "))
    }

    @Test
    fun trimsRealValuesWithoutChangingTheirMeaning() {
        assertEquals("Block B", displayOrDash("  Block B  "))
        assertEquals("0", displayOrDash("0"))
        assertEquals("false", displayOrDash("false"))
    }

    @Test
    fun doesNotConvertTheDashPlaceholderIntoAnEmptyValue() {
        assertEquals("-", displayOrDash("-"))
    }
}
