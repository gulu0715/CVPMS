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
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.Badge
import androidx.compose.material.icons.outlined.HomeWork
import androidx.compose.material.icons.outlined.Inventory2
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.PeopleAlt
import androidx.compose.material.icons.outlined.PersonAdd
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.cvpms.displayOrDash
import com.example.cvpms.tx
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
            Text(tx("Loading your community overview","正在加载社区概览"), color = CvpmsTokens.SecondaryText, style = MaterialTheme.typography.bodySmall)
        }
        return
    }

    val metrics = metricsFor(role)
    val values = data?.getAsJsonObject("data")
    val subtitle = when (role) {
        "ADMIN" -> tx("Your community, at a glance.","一览社区整体情况。")
        "GUARD" -> tx("A clear view of today's gate operations.","清晰掌握今日门岗运作。")
        else -> ""
    }
    val greeting = displayOrDash(name).substringBefore(' ')

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        if (role == "RESIDENT") {
            Surface(
                color = CvpmsTokens.Navy,
                shape = RoundedCornerShape(20.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    tx("Good day, $greeting", "你好，$greeting"),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 19.dp),
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                )
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(tx("Good day, $greeting","你好，$greeting"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                if (subtitle.isNotBlank()) Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = CvpmsTokens.SecondaryText)
            }
        }

        if (message.isNotBlank()) {
            Surface(color = CvpmsTokens.SoftAmber, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
                Text(message, modifier = Modifier.padding(14.dp), color = CvpmsTokens.Warning, style = MaterialTheme.typography.bodySmall)
            }
        }

        if (role != "RESIDENT") {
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
        }

        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tx("Your next actions","快速操作"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                Spacer(Modifier.weight(1f))
                if (role != "RESIDENT") Text(roleTitle(role), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
            }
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
                            if (role == "RESIDENT") {
                                Column(
                                    modifier = Modifier.fillMaxWidth().height(160.dp).padding(12.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.SpaceEvenly,
                                ) {
                                    Surface(
                                        color = CvpmsTokens.SoftBlue,
                                        shape = RoundedCornerShape(20.dp),
                                        modifier = Modifier.size(72.dp),
                                    ) {
                                        Icon(
                                            link.icon,
                                            contentDescription = null,
                                            tint = CvpmsTokens.Blue,
                                            modifier = Modifier.padding(15.dp),
                                        )
                                    }
                                    Text(
                                        localizedQuickTitle(link.title),
                                        style = MaterialTheme.typography.titleMedium,
                                        color = CvpmsTokens.PrimaryText,
                                        fontWeight = FontWeight.Bold,
                                        textAlign = TextAlign.Center,
                                        maxLines = 2,
                                    )
                                }
                            } else {
                                Column(Modifier.fillMaxWidth().padding(13.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Surface(
                                            color = CvpmsTokens.SoftBlue,
                                            shape = RoundedCornerShape(10.dp),
                                            modifier = Modifier.size(34.dp),
                                        ) {
                                            Icon(
                                                link.icon,
                                                null,
                                                tint = CvpmsTokens.Blue,
                                                modifier = Modifier.padding(8.dp),
                                            )
                                        }
                                        Spacer(Modifier.weight(1f))
                                        Icon(Icons.AutoMirrored.Outlined.ArrowForward, null, tint = CvpmsTokens.SecondaryText, modifier = Modifier.size(16.dp))
                                    }
                                    Text(localizedQuickTitle(link.title), style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.Bold)
                                    Text(localizedQuickDetail(link.detail), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText, lineHeight = 15.sp)
                                }
                            }
                        }
                    }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }

        val actionItems = when (role) {
            "ADMIN" -> listOf(
                Triple("Visitors on site", "visitors", Icons.Outlined.Badge),
                Triple("Parcels awaiting collection", "parcels", Icons.Outlined.Inventory2),
            )
            "GUARD" -> listOf(
                Triple("Visitors on site", "visitors", Icons.Outlined.Badge),
                Triple("Parcels awaiting collection", "collections", Icons.Outlined.Inventory2),
            )
            else -> listOf(
                Triple("Parcels awaiting collection", "parcels", Icons.Outlined.Inventory2),
                Triple("Unread parcel notifications", "notifications", Icons.Outlined.Notifications),
            )
        }
        val pending = actionItems.mapNotNull { item ->
            val count = values?.get(item.first)?.takeUnless { it.isJsonNull }?.asInt
            if (count == null || count > 0) Triple(item.first, count, item) else null
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(tx("Action required", "待处理事项"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
            if (pending.isEmpty()) {
                Surface(color = CvpmsTokens.SoftTeal, shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth()) {
                    Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Outlined.Verified, null, tint = CvpmsTokens.Teal)
                        Text(tx("No outstanding actions right now.", "目前没有需要处理的事项。"), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.PrimaryText)
                    }
                }
            } else {
                pending.forEach { entry ->
                    Card(
                        onClick = { onNavigate(entry.third.second) },
                        modifier = Modifier.fillMaxWidth(),
                        colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                        shape = RoundedCornerShape(14.dp),
                        border = BorderStroke(1.dp, CvpmsTokens.Border),
                        elevation = CardDefaults.cardElevation(0.dp),
                    ) {
                        Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Icon(entry.third.third, null, tint = CvpmsTokens.Teal)
                            Column(Modifier.weight(1f)) {
                                Text(localizedMetricLabel(entry.first), fontWeight = FontWeight.SemiBold, color = CvpmsTokens.PrimaryText)
                            }
                            Text(displayOrDash(entry.second?.toString()), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
                        }
                    }
                }
            }
        }

        if (values == null || values.entrySet().isEmpty()) {
            OutlinedButton(onClick = onRetry, modifier = Modifier.fillMaxWidth()) {
                Text(tx("Refresh action status","刷新待处理状态"))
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
                Text(localizedMetricLabel(metric.key), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText, lineHeight = 17.sp)
            }
        }
    }
}

private data class DashboardQuickLink(val route: String, val title: String, val detail: String, val icon: ImageVector)

private fun quickLinks(role: String): List<DashboardQuickLink> = when (role) {
    "ADMIN" -> listOf(
        DashboardQuickLink("units", "Residential units", "Manage units and generated access keys", Icons.Outlined.HomeWork),
        DashboardQuickLink("residents", "Resident management", "Manage resident accounts and Unit links", Icons.Outlined.PeopleAlt),
        DashboardQuickLink("visitors", "Visitor operations", "Review gate activity", Icons.Outlined.Badge),
    )
    "GUARD" -> listOf(
        DashboardQuickLink("qrvalidate", "Scan Visitor QR", "Validate a one-time visitor pass", Icons.Outlined.QrCode2),
        DashboardQuickLink("action_register_walk_in", "Register walk-in visitor", "Open visitor entry form", Icons.Outlined.PersonAdd),
        DashboardQuickLink("action_receive_parcel", "Receive parcel", "Register a delivery for a Resident", Icons.Outlined.Inventory2),
        DashboardQuickLink("action_verify_collection", "Verify collection", "Verify a resident's OTP", Icons.Outlined.Verified),
        DashboardQuickLink("visitors", "Visitor check-out", "Manage visitors currently on site", Icons.Outlined.Badge),
    )
    else -> listOf(
        DashboardQuickLink("action_create_visitor_pass", "Visitor pass", "", Icons.Outlined.QrCode2),
        DashboardQuickLink("parcels", "My parcels", "", Icons.Outlined.Inventory2),
        DashboardQuickLink("household", "Household members", "", Icons.Outlined.PeopleAlt),
        DashboardQuickLink("notifications", "Notifications", "", Icons.Outlined.Notifications),
    )
}

private fun metricsFor(role: String): List<DashboardMetric> {
    val blue = CvpmsTokens.Blue
    val teal = CvpmsTokens.Teal
    val amber = CvpmsTokens.Warning
    return when (role) {
        "ADMIN" -> listOf(
            DashboardMetric("Accounts", "User accounts", Icons.Outlined.PeopleAlt, blue, CvpmsTokens.SoftBlue),
            DashboardMetric("Residents", "Active residents", Icons.Outlined.PeopleAlt, teal, CvpmsTokens.SoftTeal),
            DashboardMetric("Residential units", "Residential units", Icons.Outlined.HomeWork, blue, CvpmsTokens.SoftBlue),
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

@Composable
private fun localizedMetricLabel(key: String): String = tx(
    key,
    when(key) {
        "Accounts" -> "用户账号"
        "Residents" -> "住户人数"
        "Residential units" -> "住宅单位"
        "Visitors on site" -> "当前在场访客"
        "Parcels awaiting collection" -> "待领取包裹"
        "Collections (last 24 hours)" -> "过去 24 小时领取"
        "My units" -> "我的住宅单位"
        "Visitor passes" -> "访客通行证"
        "Visitor records" -> "访客记录"
        "Unread parcel notifications" -> "未读包裹通知"
        else -> key
    }
)

@Composable
private fun localizedQuickTitle(value: String): String = tx(value, when(value) {
    "Approvals" -> "账号"
    "Scan Visitor QR" -> "扫描访客二维码"
    "Register walk-in visitor" -> "登记临时访客"
    "Receive parcel" -> "接收包裹"
    "Verify collection" -> "验证包裹领取"
    "Residential units" -> "住宅单位"
    "Visitor records" -> "访客记录"
    "Parcel receiving" -> "包裹接收"
    "QR validation" -> "二维码验证"
    "Visitors" -> "访客"
    "Collections" -> "包裹领取"
    "Visitor pass" -> "访客通行证"
    "My unit" -> "我的单位"
    "Household" -> "家庭成员"
    "Household members" -> "家庭成员"
    "My parcels" -> "我的包裹"
    "Notifications" -> "通知"
    else -> value
})

@Composable
private fun localizedQuickDetail(value: String): String = tx(value, when(value) {
    "Review account requests" -> "审核账号申请"
    "Manage unit records" -> "管理住宅单位资料"
    "Review gate activity" -> "查看门岗活动"
    "Review parcel records" -> "查看包裹记录"
    "Scan a visitor pass" -> "扫描访客通行证"
    "Register a walk-in" -> "登记临时访客"
    "Validate a one-time visitor pass" -> "验证一次性访客通行证"
    "Open visitor entry form" -> "打开访客登记表单"
    "Register a delivery for a Resident" -> "登记住户包裹送达"
    "Verify a resident's OTP" -> "验证住户领取 OTP"
    "Register a delivery" -> "登记包裹送达"
    "Verify collection OTP" -> "验证包裹领取 OTP"
    "Pre-approve a guest" -> "预先批准访客"
    "View shared unit access" -> "查看住宅共享权限"
    "Manage household members" -> "管理家庭住户"
    "Review parcel status" -> "查看包裹状态"
    else -> value
})

@Composable
private fun roleTitle(role: String) = tx(
    when(role) { "ADMIN" -> "ADMINISTRATOR WORKSPACE"; "GUARD" -> "SECURITY OPERATIONS"; else -> "RESIDENT PORTAL" },
    when(role) { "ADMIN" -> "管理员工作区"; "GUARD" -> "保安工作区"; else -> "住户门户" }
)

@Composable
private fun roleMessage(role: String) = tx(
    when(role) {
        "ADMIN" -> "Manage residents, units and daily community activity."
        "GUARD" -> "Keep visitor entry and parcel handover moving securely."
        else -> ""
    },
    when(role) {
        "ADMIN" -> "管理住户、住宅单位及社区日常活动。"
        "GUARD" -> "安全处理访客进出与包裹交接。"
        else -> ""
    }
)
