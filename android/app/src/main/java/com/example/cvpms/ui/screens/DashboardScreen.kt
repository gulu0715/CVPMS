package com.example.cvpms.ui.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowForward
import androidx.compose.material.icons.outlined.Badge
import androidx.compose.material.icons.outlined.HomeWork
import androidx.compose.material.icons.outlined.Inventory2
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.PeopleAlt
import androidx.compose.material.icons.outlined.QrCode2
import androidx.compose.material.icons.outlined.Security
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonObject

private data class DashboardMetric(
    val key: String,
    val label: String,
    val icon: ImageVector,
    val tint: Color,
    val background: Color,
)

@Composable
fun DashboardScreen(
    data: JsonObject?,
    role: String,
    name: String,
    loading: Boolean,
    message: String,
    onRetry: () -> Unit,
    onNavigate: (String) -> Unit = {},
) {
    if (loading) {
        Column(
            modifier = Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            CircularProgressIndicator(color = CvpmsTokens.Teal)
            Spacer(Modifier.height(12.dp))
            Text("Loading your community overview", color = CvpmsTokens.SecondaryText, style = MaterialTheme.typography.bodySmall)
        }
        return
    }

    val metrics = metricsFor(role)
    val values = data?.getAsJsonObject("data")
    val subtitle = when (role) {
        "ADMIN" -> "Your community, at a glance."
        "GUARD" -> "A clear view of today's gate operations."
        else -> "Your home and community, in one place."
    }
    val greeting = name.trim().substringBefore(' ').ifBlank { "there" }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text("Good day, $greeting", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
            Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = CvpmsTokens.SecondaryText)
        }

        if (message.isNotBlank()) {
            Surface(color = CvpmsTokens.SoftAmber, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
                Text(message, modifier = Modifier.padding(14.dp), color = CvpmsTokens.Warning, style = MaterialTheme.typography.bodySmall)
            }
        }

        Surface(color = CvpmsTokens.Navy, shape = RoundedCornerShape(22.dp), modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(20.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Surface(color = Color.White.copy(alpha = 0.12f), shape = RoundedCornerShape(14.dp), modifier = Modifier.size(48.dp)) {
                    Icon(
                        imageVector = when (role) {
                            "ADMIN" -> Icons.Outlined.Security
                            "GUARD" -> Icons.Outlined.Badge
                            else -> Icons.Outlined.HomeWork
                        },
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.padding(12.dp),
                    )
                }
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(roleTitle(role), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 1.sp)
                    Text(roleMessage(role), color = Color.White.copy(alpha = 0.86f), style = MaterialTheme.typography.bodySmall)
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Community overview", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                Spacer(Modifier.weight(1f))
                Text("LIVE DATA", style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 0.8.sp)
            }
            if (values == null || values.entrySet().isEmpty()) {
                Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface), shape = RoundedCornerShape(16.dp)) {
                    Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("No overview data available", fontWeight = FontWeight.SemiBold, color = CvpmsTokens.PrimaryText)
                        Text("Check your account access and network connection, then try again.", style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                        OutlinedButton(onClick = onRetry) { Text("Refresh data") }
                    }
                }
            } else {
                metrics.chunked(2).forEach { pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
                        pair.forEach { metric ->
                            val value = values.get(metric.key)?.let { element ->
                                if (element.isJsonNull) "—" else runCatching { element.asString }.getOrDefault(element.toString())
                            } ?: "—"
                            MetricCard(metric, value, Modifier.weight(1f))
                        }
                        if (pair.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Quick access", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
            quickLinks(role).chunked(2).forEach { pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(11.dp), modifier = Modifier.fillMaxWidth()) {
                    pair.forEach { link ->
                        Card(
                            onClick = { onNavigate(link.route) },
                            modifier = Modifier.weight(1f),
                            colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                            shape = RoundedCornerShape(16.dp),
                            border = BorderStroke(1.dp, CvpmsTokens.Border),
                            elevation = CardDefaults.cardElevation(0.dp),
                        ) {
                            Column(Modifier.fillMaxWidth().padding(13.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Surface(color = CvpmsTokens.SoftBlue, shape = RoundedCornerShape(10.dp), modifier = Modifier.size(34.dp)) {
                                        Icon(link.icon, null, tint = CvpmsTokens.Blue, modifier = Modifier.padding(8.dp))
                                    }
                                    Spacer(Modifier.weight(1f))
                                    Icon(Icons.Outlined.ArrowForward, null, tint = CvpmsTokens.SecondaryText, modifier = Modifier.size(16.dp))
                                }
                                Text(link.title, style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.Bold)
                                Text(link.detail, style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText, lineHeight = 15.sp)
                            }
                        }
                    }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Quick guide", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
            Card(
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                shape = RoundedCornerShape(16.dp),
                elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
            ) {
                Text(roleGuide(role), modifier = Modifier.fillMaxWidth().padding(16.dp), color = CvpmsTokens.SecondaryText, style = MaterialTheme.typography.bodyMedium, lineHeight = 22.sp)
            }
        }
    }
}

@Composable
private fun MetricCard(metric: DashboardMetric, value: String, modifier: Modifier = Modifier) {
    Card(
        modifier = modifier,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        shape = RoundedCornerShape(16.dp),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
        border = BorderStroke(1.dp, CvpmsTokens.Border),
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Surface(color = metric.background, shape = RoundedCornerShape(11.dp), modifier = Modifier.size(36.dp)) {
                Icon(metric.icon, contentDescription = null, tint = metric.tint, modifier = Modifier.padding(9.dp))
            }
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(value, fontSize = 25.sp, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                Text(metric.label, style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText, lineHeight = 17.sp)
            }
        }
    }
}

private data class DashboardQuickLink(val route: String, val title: String, val detail: String, val icon: ImageVector)

private fun quickLinks(role: String): List<DashboardQuickLink> = when (role) {
    "ADMIN" -> listOf(
        DashboardQuickLink("accounts", "Approvals", "Review account requests", Icons.Outlined.Verified),
        DashboardQuickLink("units", "Residential units", "Manage unit records", Icons.Outlined.HomeWork),
        DashboardQuickLink("visitors", "Visitor records", "Review gate activity", Icons.Outlined.Badge),
        DashboardQuickLink("parcels", "Parcel receiving", "Review parcel records", Icons.Outlined.Inventory2),
    )
    "GUARD" -> listOf(
        DashboardQuickLink("qrvalidate", "QR validation", "Scan a visitor pass", Icons.Outlined.QrCode2),
        DashboardQuickLink("visitors", "Visitors", "Register a walk-in", Icons.Outlined.Badge),
        DashboardQuickLink("parcels", "Receive parcel", "Register a delivery", Icons.Outlined.Inventory2),
        DashboardQuickLink("collections", "Collections", "Verify collection OTP", Icons.Outlined.Verified),
    )
    else -> listOf(
        DashboardQuickLink("preapprovals", "Visitor pass", "Pre-approve a guest", Icons.Outlined.QrCode2),
        DashboardQuickLink("units", "My unit", "View shared unit access", Icons.Outlined.HomeWork),
        DashboardQuickLink("household", "Household", "Manage invitations", Icons.Outlined.PeopleAlt),
        DashboardQuickLink("parcels", "My parcels", "Review parcel status", Icons.Outlined.Inventory2),
    )
}

private fun metricsFor(role: String): List<DashboardMetric> {
    val blue = CvpmsTokens.Blue
    val teal = CvpmsTokens.Teal
    val amber = CvpmsTokens.Warning
    return when (role) {
        "ADMIN" -> listOf(
            DashboardMetric("Accounts", "User accounts", Icons.Outlined.PeopleAlt, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Pending approvals", "Pending approvals", Icons.Outlined.Verified, amber, CvpmsTokens.SoftAmber),
            DashboardMetric("Residential units", "Residential units", Icons.Outlined.HomeWork, teal, CvpmsTokens.SoftTeal),
            DashboardMetric("Visitors on site", "Visitors on site", Icons.Outlined.Badge, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Parcels awaiting collection", "Parcels awaiting collection", Icons.Outlined.Inventory2, amber, CvpmsTokens.SoftAmber),
        )
        "GUARD" -> listOf(
            DashboardMetric("Visitors on site", "Visitors on site", Icons.Outlined.Badge, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Parcels awaiting collection", "Parcels awaiting collection", Icons.Outlined.Inventory2, amber, CvpmsTokens.SoftAmber),
            DashboardMetric("Collections (last 24 hours)", "Collections · 24 hours", Icons.Outlined.Verified, teal, CvpmsTokens.SoftTeal),
        )
        else -> listOf(
            DashboardMetric("My units", "My units", Icons.Outlined.HomeWork, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Visitor passes", "Visitor passes", Icons.Outlined.QrCode2, teal, CvpmsTokens.SoftTeal),
            DashboardMetric("Visitor records", "Visitor records", Icons.Outlined.Badge, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Parcels awaiting collection", "Parcels awaiting collection", Icons.Outlined.Inventory2, amber, CvpmsTokens.SoftAmber),
            DashboardMetric("Unread parcel notifications", "Unread notifications", Icons.Outlined.Notifications, teal, CvpmsTokens.SoftTeal),
        )
    }
}

private fun roleTitle(role: String) = when (role) {
    "ADMIN" -> "ADMINISTRATOR WORKSPACE"
    "GUARD" -> "SECURITY OPERATIONS"
    else -> "RESIDENT PORTAL"
}

private fun roleMessage(role: String) = when (role) {
    "ADMIN" -> "Manage residents, units and daily community activity."
    "GUARD" -> "Keep visitor entry and parcel handover moving securely."
    else -> "Stay up to date with visitors, household access and parcels."
}

private fun roleGuide(role: String) = when (role) {
    "ADMIN" -> "Review account approvals, maintain residential units and monitor visitor, parcel and collection activity. Sensitive changes are processed through role-checked Supabase functions."
    "GUARD" -> "Validate one-time visitor QR passes, register walk-in visitors, receive parcels and verify collection OTPs. Each protected action is checked by the backend."
    else -> "Create visitor passes before guests arrive, review parcel notifications and manage household invitations when you are the Primary Resident. Your data is restricted to your active unit memberships."
}
