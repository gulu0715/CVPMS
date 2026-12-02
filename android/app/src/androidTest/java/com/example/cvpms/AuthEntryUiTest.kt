package com.example.cvpms

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AuthEntryUiTest {
    @get:Rule
    val composeRule = createAndroidComposeRule<MainActivity>()

    @Test
    fun unauthenticatedResidentCanOpenRegistrationForm() {
        composeRule.waitUntil(timeoutMillis = 10_000) {
            composeRule.onAllNodesWithText("Welcome back").fetchSemanticsNodes().isNotEmpty()
        }

        composeRule.onAllNodesWithText("Community Visitor and Parcel Management System").assertCountEquals(0)
        composeRule.onAllNodesWithText("社区访客与包裹管理系统").assertCountEquals(0)

        composeRule.onNodeWithText("New resident? Create an account").performClick()

        composeRule.onNodeWithText("Create your resident account").assertIsDisplayed()
        composeRule.onNodeWithText("Unit Access Key").assertIsDisplayed()
        composeRule.onNodeWithText("Confirm password").assertIsDisplayed()
        composeRule.onNodeWithText("Create account").assertIsDisplayed()
    }
}
