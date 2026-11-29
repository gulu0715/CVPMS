package com.example.cvpms.ui.navigation

import com.example.cvpms.*
import androidx.compose.foundation.Image
import com.example.cvpms.ui.screens.FeatureScreen
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Logout
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.res.painterResource
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonObject

private data class NativeNavItem(val route:String,val title:String,val subtitle:String,val icon:ImageVector)
private data class NativeNavSection(val title:String,val chineseTitle:String,val routes:List<String>,val nestedRoutes:Set<String> = emptySet())

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CvpmsNativeShell(api:CvpmsApiClient,store:SecureSessionStore,user:JsonObject,language:String,onLanguageChange:(String)->Unit,onLogout:()->Unit,initialNotificationEntityId:String="") {
    val role=user.get("role")?.asString?: "RESIDENT"
    val displayName=user.get("display_name")?.asString?: "CVPMS User"
    val items=nativeNavigationFor(role)
    // Every role starts at Dashboard. Pending work is surfaced there rather than forcing navigation.
    var selected by remember(role,initialNotificationEntityId){mutableStateOf(if(initialNotificationEntityId.isNotBlank() && items.any{it.route=="notifications"}) "notifications" else "dashboard")}
    var showMore by remember{mutableStateOf(false)}
    var pendingEntityNavigation by remember { mutableStateOf<Pair<String, String>?>(null) }
    val pinned=when(role){"ADMIN"->listOf("dashboard","accounts","units");"GUARD"->listOf("dashboard","qrvalidate","parcels");else->listOf("dashboard","preapprovals","parcels")}
    val pinnedItems=pinned.mapNotNull{r->items.firstOrNull{it.route==r}}
    val menuItems=items
    val menuSections=nativeMenuSections(role)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val useNavigationRail = shouldUseNavigationRail(maxWidth.value.toInt())
        Scaffold(
        topBar={
            Surface(
                color=CvpmsTokens.Surface,
                shadowElevation=0.dp,
                modifier=Modifier.fillMaxWidth().statusBarsPadding(),
            ) {
                Row(Modifier.fillMaxWidth().height(74.dp).padding(horizontal=18.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(11.dp)) {
                    Surface(color=CvpmsTokens.Navy,shape=RoundedCornerShape(13.dp),modifier=Modifier.size(44.dp)) {
                        Image(
                            painter = painterResource(id = com.example.cvpms.R.drawable.cvpms_brand_mark),
                            contentDescription = "CVPMS",
                            modifier = Modifier.fillMaxSize().padding(4.dp),
                        )
                    }
                    Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(0.dp)) {
                        Text("CVPMS",style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy,letterSpacing=(-0.3).sp)
                        Text(
                            "社区访客与包裹管理系统",
                            style=MaterialTheme.typography.labelSmall,
                            fontSize=8.sp,
                            color=CvpmsTokens.SecondaryText,
                            maxLines=1,
                        )
                        Text(
                            "Community Visitor and Parcel Management System",
                            style=MaterialTheme.typography.labelSmall,
                            fontSize=7.sp,
                            color=CvpmsTokens.SecondaryText,
                            maxLines=1,
                        )
                        Text("${tx(roleLabel(role))} ${tx("WORKSPACE")}",style=MaterialTheme.typography.labelSmall,fontSize=8.sp,color=CvpmsTokens.Teal,letterSpacing=0.5.sp)
                    }
                    TextButton(onClick={onLanguageChange(if(language=="en") "zh" else "en")}) {
                        Text(if(language=="en") "中文" else "EN",fontWeight=FontWeight.Bold,color=CvpmsTokens.Blue)
                    }
                    if(role=="ADMIN") IconButton(onClick={selected="notifications"}){Icon(Icons.Outlined.NotificationsNone,tx("Notifications","通知"),tint=CvpmsTokens.SecondaryText)}
                    IconButton(onClick={selected="profile";showMore=false}) {
                        Surface(color=CvpmsTokens.SoftTeal,shape=RoundedCornerShape(50),modifier=Modifier.size(36.dp)) {
                            Box(contentAlignment=Alignment.Center) {
                                Text(displayName.trim().firstOrNull()?.uppercase()?:"U",color=CvpmsTokens.Teal,fontWeight=FontWeight.Bold)
                            }
                        }
                    }
                }
                HorizontalDivider(color=CvpmsTokens.Border.copy(alpha=0.75f))
            }
        },
        bottomBar={
            if (!useNavigationRail) {
            NavigationBar(containerColor=CvpmsTokens.Surface,tonalElevation=0.dp) {
                pinnedItems.forEach{item->NavigationBarItem(selected=selected==item.route,onClick={selected=item.route},icon={Icon(item.icon,item.title)},label={Text(bilingualBottomLabel(item.route, role),maxLines=2,fontSize=10.sp,lineHeight=11.sp)},colors=NavigationBarItemDefaults.colors(selectedIconColor=CvpmsTokens.Navy,selectedTextColor=CvpmsTokens.Navy,indicatorColor=CvpmsTokens.SoftBlue,unselectedIconColor=CvpmsTokens.SecondaryText,unselectedTextColor=CvpmsTokens.SecondaryText))}
                NavigationBarItem(selected=selected !in pinned,onClick={showMore=true},icon={Icon(Icons.Outlined.MoreHoriz,"More options")},label={Text("更多\nMore")},colors=NavigationBarItemDefaults.colors(selectedIconColor=CvpmsTokens.Navy,selectedTextColor=CvpmsTokens.Navy,indicatorColor=CvpmsTokens.SoftBlue,unselectedIconColor=CvpmsTokens.SecondaryText,unselectedTextColor=CvpmsTokens.SecondaryText))
            }
            }
        },
        containerColor=CvpmsTokens.Background,
        ){padding ->
            Row(Modifier.fillMaxSize().padding(padding)) {
                if (useNavigationRail) {
                    NavigationRail(
                        containerColor = CvpmsTokens.Surface,
                        contentColor = CvpmsTokens.PrimaryText,
                    ) {
                        pinnedItems.forEach { item ->
                            NavigationRailItem(
                                selected = selected == item.route,
                                onClick = { selected = item.route },
                                icon = { Icon(item.icon, item.title) },
                                label = { Text(bilingualBottomLabel(item.route, role)) },
                                alwaysShowLabel = true,
                                colors = NavigationRailItemDefaults.colors(
                                    selectedIconColor = CvpmsTokens.Navy,
                                    selectedTextColor = CvpmsTokens.Navy,
                                    indicatorColor = CvpmsTokens.SoftBlue,
                                    unselectedIconColor = CvpmsTokens.SecondaryText,
                                    unselectedTextColor = CvpmsTokens.SecondaryText,
                                ),
                            )
                        }
                        Spacer(Modifier.weight(1f))
                        NavigationRailItem(
                            selected = selected !in pinned,
                            onClick = { showMore = true },
                            icon = { Icon(Icons.Outlined.MoreHoriz, "More options") },
                            label = { Text("更多\nMore") },
                            alwaysShowLabel = true,
                            colors = NavigationRailItemDefaults.colors(
                                selectedIconColor = CvpmsTokens.Navy,
                                selectedTextColor = CvpmsTokens.Navy,
                                indicatorColor = CvpmsTokens.SoftBlue,
                                unselectedIconColor = CvpmsTokens.SecondaryText,
                                unselectedTextColor = CvpmsTokens.SecondaryText,
                            ),
                        )
                    }
                }
                FeatureScreen(
                    api,
                    selected,
                    role,
                    displayName,
                    Modifier.weight(1f).fillMaxHeight(),
                    onNavigate = { target ->
                        if (canNavigateToNativeRoute(role, target)) selected = target
                    },
                    initialNotificationEntityId = initialNotificationEntityId,
                    targetEntityRoute = pendingEntityNavigation?.first.orEmpty(),
                    targetEntityId = pendingEntityNavigation?.second.orEmpty(),
                    onTargetEntityHandled = { pendingEntityNavigation = null },
                    onNavigateToEntity = { targetRoute, entityId ->
                        if (canNavigateToNativeRoute(role, targetRoute)) {
                            pendingEntityNavigation = targetRoute to entityId
                            selected = targetRoute
                        }
                    },
                )
            }
        }
    }
    if(showMore) ModalBottomSheet(onDismissRequest={showMore=false},containerColor=CvpmsTokens.Surface,dragHandle={BottomSheetDefaults.DragHandle(color=CvpmsTokens.Border)}) {
        Column(
            Modifier.fillMaxWidth()
                .heightIn(max = 640.dp)
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal=18.dp)
                .padding(bottom=18.dp)
        ) {
            Text(tx("Workspace menu","工作区菜单"),style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
            Text(tx("More tools for ${roleLabel(role).lowercase()}","更多${if(role=="ADMIN") "管理员" else if(role=="GUARD") "保安" else "住户"}工具"),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText,modifier=Modifier.padding(top=3.dp,bottom=12.dp))
            menuSections.forEachIndexed { sectionIndex, section ->
                if (sectionIndex > 0) {
                    Spacer(Modifier.height(8.dp))
                    HorizontalDivider(
                        Modifier.padding(horizontal = 4.dp),
                        color = CvpmsTokens.Border.copy(alpha = 0.8f),
                    )
                }
                Text(
                    tx(section.title, section.chineseTitle),
                    modifier = Modifier.fillMaxWidth().padding(start = 12.dp, top = 10.dp, bottom = 5.dp),
                    style = MaterialTheme.typography.labelSmall.copy(letterSpacing = 1.1.sp),
                    fontWeight = FontWeight.Bold,
                    color = CvpmsTokens.Teal,
                )
                section.routes.forEach { route ->
                    val item = menuItems.firstOrNull { it.route == route }
                    if (item != null) {
                        val nested = route in section.nestedRoutes
                        NavigationDrawerItem(
                            label = {
                                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(
                                        localizedRouteTitle(item.route, role),
                                        fontWeight = FontWeight.SemiBold,
                                        style = if (nested) MaterialTheme.typography.bodyLarge else MaterialTheme.typography.titleSmall,
                                    )
                                    Text(
                                        localizedRouteSubtitle(item.route, role),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = CvpmsTokens.SecondaryText,
                                    )
                                }
                            },
                            selected = selected == item.route,
                            onClick = { selected = item.route; showMore = false },
                            icon = { Icon(item.icon, null, modifier = Modifier.size(if (nested) 20.dp else 23.dp)) },
                            modifier = Modifier.padding(start = if (nested) 20.dp else 0.dp, top = 2.dp, bottom = 2.dp),
                            shape = RoundedCornerShape(16.dp),
                            colors = NavigationDrawerItemDefaults.colors(
                                selectedContainerColor = CvpmsTokens.SoftBlue,
                                selectedIconColor = CvpmsTokens.Navy,
                                selectedTextColor = CvpmsTokens.Navy,
                                unselectedIconColor = CvpmsTokens.SecondaryText,
                                unselectedTextColor = CvpmsTokens.PrimaryText,
                            ),
                        )
                    }
                }
            }
            HorizontalDivider(Modifier.padding(vertical=10.dp),color=CvpmsTokens.Border)
            NavigationDrawerItem(label={Text(tx("Sign out","退出登录"),fontWeight=FontWeight.SemiBold)},selected=false,onClick={showMore=false;onLogout()},icon={Icon(Icons.AutoMirrored.Outlined.Logout,null)},colors=NavigationDrawerItemDefaults.colors(unselectedIconColor=CvpmsTokens.Error,unselectedTextColor=CvpmsTokens.Error))
        }
    }
}

private fun nativeMenuSections(role: String): List<NativeNavSection> = when (role) {
    "ADMIN" -> listOf(
        NativeNavSection("OVERVIEW", "概览", listOf("dashboard")),
        NativeNavSection(
            "COMMUNITY MANAGEMENT",
            "社区管理",
            listOf("accounts", "residents", "units"),
        ),
        NativeNavSection("VISITOR MANAGEMENT", "访客管理", listOf("visitors", "preapprovals")),
        NativeNavSection("PARCEL MANAGEMENT", "包裹管理", listOf("parcels", "collections")),
        NativeNavSection("SYSTEM", "系统", listOf("notifications", "profile")),
    )
    "GUARD" -> listOf(
        NativeNavSection("OVERVIEW", "概览", listOf("dashboard")),
        NativeNavSection("GATE OPERATIONS", "门岗业务", listOf("units", "visitors", "qrvalidate")),
        NativeNavSection("PARCEL OPERATIONS", "包裹业务", listOf("parcels", "collections")),
        NativeNavSection("ACCOUNT", "账号", listOf("profile")),
    )
    else -> listOf(
        NativeNavSection("OVERVIEW", "概览", listOf("dashboard")),
        NativeNavSection("UNIT & HOUSEHOLD", "住宅与家庭", listOf("units", "household")),
        NativeNavSection("VISITOR MANAGEMENT", "访客管理", listOf("preapprovals", "visitors")),
        NativeNavSection("PARCEL MANAGEMENT", "包裹管理", listOf("parcels", "collections")),
        NativeNavSection("ACCOUNT & UPDATES", "账号与通知", listOf("notifications", "profile")),
    )
}

private fun nativeNavigationFor(role: String): List<NativeNavItem> {
    val catalog = listOf(
        NativeNavItem("dashboard", "Dashboard", "Community overview", Icons.Outlined.Dashboard),
        NativeNavItem("accounts", "User Account Management", "Account access and roles", Icons.Outlined.PeopleAlt),
        NativeNavItem("units", "Unit Management", "Residential units", Icons.Outlined.HomeWork),
        NativeNavItem("residents", "Resident Management", "Resident membership", Icons.Outlined.PeopleAlt),
        NativeNavItem("household", "Household Members", "Residents linked to your Unit", Icons.Outlined.PeopleAlt),
        NativeNavItem("visitors", when (role) { "RESIDENT" -> "Unit Visitor Records"; "ADMIN" -> "Community Visitor Records"; else -> "Visitor Record Management" }, "Check-in and check-out", Icons.Outlined.Badge),
        NativeNavItem("preapprovals", "Visitor Pre-Approval Management", "Visitor passes", Icons.Outlined.QrCode2),
        NativeNavItem("qrvalidate", "Visitor QR Validation", "Scan one-time pass", Icons.Outlined.QrCodeScanner),
        NativeNavItem("parcels", "Parcel Receiving Management", "Received parcels", Icons.Outlined.Inventory2),
        NativeNavItem("collections", "Parcel Collection Management", "Verified collections", Icons.Outlined.Verified),
        NativeNavItem("notifications", "Notifications", "Personal updates", Icons.Outlined.Notifications),
        NativeNavItem("profile", "Profile", "Account settings", Icons.Outlined.AccountCircle),
    ).associateBy { it.route }

    return nativeNavigationRouteIds(role).mapNotNull(catalog::get)
}
private fun bilingualBottomLabel(route: String, role: String): String = when(route) {
    "dashboard" -> "主页\nHome"
    "accounts" -> "账号\nAccounts"
    "units" -> "单位\nUnits"
    "qrvalidate" -> "二维码\nQR Code"
    "visitors" -> "访客\nVisitors"
    "preapprovals" -> "通行证\nPasses"
    "parcels" -> "包裹\nParcels"
    "collections" -> "领取记录\nCollections"
    "notifications" -> "通知\nNotifications"
    "profile" -> "个人资料\nProfile"
    else -> if (role == "ADMIN") "管理\nManage" else "更多\nMore"
}

private fun bottomLabel(route:String, role:String)=when(route){
    "dashboard" -> "Home"
    "accounts" -> "Accounts"
    "units" -> "Units"
    "visitors" -> if (role == "RESIDENT") "Visitors" else "Visitors"
    "qrvalidate" -> "QR scan"
    "preapprovals" -> if (role == "RESIDENT") "Passes" else "Passes"
    "parcels" -> if (role == "RESIDENT") "Parcels" else "Parcels"
    else -> route
}
private fun roleLabel(role:String)=when(role){"ADMIN"->"ADMINISTRATOR";"GUARD"->"SECURITY GUARD";else->"RESIDENT"}

@Composable
private fun localizedRouteTitle(route:String, role:String):String = tx(
    when {
        route == "collections" && role == "RESIDENT" -> "My Collection Records"
        route == "preapprovals" && role == "RESIDENT" -> "My Visitor Passes"
        route == "visitors" && role == "RESIDENT" -> "Unit Visitor Records"
        route == "visitors" && role == "ADMIN" -> "Community Visitor Records"
        route == "parcels" && role == "RESIDENT" -> "My Parcels"
        route == "notifications" && role == "RESIDENT" -> "Notifications"
        route == "units" && role == "RESIDENT" -> "My Unit"
        route == "dashboard" -> "Dashboard"
        route == "accounts" -> "User Account Management"
        route == "residents" -> "Resident Management"
        route == "units" -> "Unit Management"
        route == "household" -> "Household Members"
        route == "visitors" -> "Visitor Record Management"
        route == "preapprovals" -> "Visitor Pre-Approval Management"
        route == "parcels" -> "Parcel Receiving Management"
        route == "collections" -> "Parcel Collection Management"
        route == "notifications" -> "Notifications"
        route == "qrvalidate" -> "Visitor QR Validation"
        route == "profile" -> "Profile"
        else -> "Dashboard"
    },
    when {
        route == "collections" && role == "RESIDENT" -> "我的包裹领取记录"
        route == "preapprovals" && role == "RESIDENT" -> "我的访客通行证"
        route == "visitors" && role == "RESIDENT" -> "住宅单位访客记录"
        route == "visitors" && role == "ADMIN" -> "社区访客记录"
        route == "parcels" && role == "RESIDENT" -> "我的包裹"
        route == "notifications" && role == "RESIDENT" -> "通知"
        route == "units" && role == "RESIDENT" -> "我的住宅单位"
        route == "dashboard" -> "控制台"
        route == "accounts" -> "用户账号管理"
        route == "residents" -> "住户管理"
        route == "units" -> "单位管理"
        route == "household" -> "家庭成员"
        route == "visitors" -> "访客记录管理"
        route == "preapprovals" -> "访客预先批准管理"
        route == "parcels" -> "包裹接收管理"
        route == "collections" -> "包裹领取管理"
        route == "notifications" -> "通知"
        route == "qrvalidate" -> "访客二维码验证"
        route == "profile" -> "个人资料"
        else -> "控制台"
    }
)
@Composable
private fun localizedRouteSubtitle(route:String, role:String):String = tx(
    when {
        route == "collections" && role == "RESIDENT" -> "Your completed parcel collection records"
        route == "preapprovals" && role == "RESIDENT" -> "Passes created for your visitors"
        route == "visitors" && role == "RESIDENT" -> "Review visitor entry records for your shared Unit"
        route == "visitors" && role == "ADMIN" -> "Review visitor entry history across the community"
        route == "parcels" && role == "RESIDENT" -> "Parcels assigned to you or shared with you"
        route == "notifications" && role == "RESIDENT" -> "Updates about visitors and parcels"
        route == "units" && role == "RESIDENT" -> "View your active residential Unit"
        route == "dashboard" -> "Community overview"
        route == "accounts" -> "Account access and roles"
        route == "residents" -> "Manage resident membership records"
        route == "units" -> "Residential units"
        route == "household" -> "Independent household accounts"
        route == "visitors" -> "Check-in and check-out"
        route == "preapprovals" -> "Visitor passes"
        route == "parcels" -> "Received parcels"
        route == "collections" -> "Verified collections"
        route == "notifications" -> "Parcel notifications"
        route == "qrvalidate" -> "Scan one-time pass"
        else -> "Account settings"
    },
    when {
        route == "collections" && role == "RESIDENT" -> "已完成的包裹领取记录"
        route == "preapprovals" && role == "RESIDENT" -> "为访客建立的通行证"
        route == "visitors" && role == "RESIDENT" -> "查看同一住宅单位的访客出入记录"
        route == "visitors" && role == "ADMIN" -> "查看整个社区的访客出入记录"
        route == "parcels" && role == "RESIDENT" -> "分配给你或与你共享的包裹"
        route == "notifications" && role == "RESIDENT" -> "访客与包裹动态"
        route == "units" && role == "RESIDENT" -> "查看已关联的住宅单位"
        route == "dashboard" -> "社区概览"
        route == "accounts" -> "账号与权限"
        route == "residents" -> "管理已关联单位的住户资料"
        route == "units" -> "住宅单位"
        route == "household" -> "独立家庭账号"
        route == "visitors" -> "访客登记与离场"
        route == "preapprovals" -> "访客通行证"
        route == "parcels" -> "已接收的包裹"
        route == "collections" -> "已验证的领取记录"
        route == "notifications" -> "包裹通知"
        route == "qrvalidate" -> "扫描一次性通行证"
        else -> "账号设置"
    }
)
@Composable
private fun localizedBottomLabel(route:String, role:String):String = tx(
    bottomLabel(route, role),
    when (route) {
        "dashboard" -> "主页"
        "accounts" -> "账号"
        "units" -> "单位"
        "visitors" -> "访客"
        "qrvalidate" -> "二维码"
        "preapprovals" -> "通行证"
        "parcels" -> "包裹"
        else -> route
    },
)
