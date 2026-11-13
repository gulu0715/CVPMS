package com.example.cvpms

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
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
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonObject

private data class NativeNavItem(val route:String,val title:String,val subtitle:String,val icon:ImageVector)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CvpmsNativeShell(api:CvpmsApiClient,store:SecureSessionStore,user:JsonObject,onLogout:()->Unit) {
    val role=user.get("role")?.asString?: "RESIDENT"
    val displayName=user.get("display_name")?.asString?: "CVPMS User"
    val items=nativeNavigationFor(role)
    val initial=if(user.get("can_accept_household_invitation")?.asBoolean==true)"household" else "dashboard"
    var selected by remember(role,initial){mutableStateOf(initial)}
    var showMore by remember{mutableStateOf(false)}
    val pinned=when(role){"ADMIN"->listOf("dashboard","accounts","units");"GUARD"->listOf("dashboard","visitors","qrvalidate");else->listOf("dashboard","units","preapprovals")}
    val pinnedItems=pinned.mapNotNull{r->items.firstOrNull{it.route==r}}
    val overflow=items.filter{it.route !in pinned}
    Scaffold(
        topBar={
            Surface(color=CvpmsTokens.Surface,shadowElevation=0.dp) {
                Row(Modifier.fillMaxWidth().height(66.dp).padding(horizontal=18.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(11.dp)) {
                    Surface(color=CvpmsTokens.Navy,shape=RoundedCornerShape(12.dp),modifier=Modifier.size(39.dp)){Icon(Icons.Outlined.HomeWork,null,tint=Color.White,modifier=Modifier.padding(10.dp))}
                    Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(1.dp)) {
                        Text("CVPMS",style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy,letterSpacing=(-0.3).sp)
                        Text("${roleLabel(role)} WORKSPACE",style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.Teal,letterSpacing=0.8.sp)
                    }
                    if(role=="ADMIN") IconButton(onClick={selected="notifications"}){Icon(Icons.Outlined.NotificationsNone,"Notifications",tint=CvpmsTokens.SecondaryText)}
                    Surface(color=CvpmsTokens.SoftTeal,shape=RoundedCornerShape(50),modifier=Modifier.size(36.dp)){Box(contentAlignment=Alignment.Center){Text(displayName.trim().firstOrNull()?.uppercase()?:"U",color=CvpmsTokens.Teal,fontWeight=FontWeight.Bold)}}
                }
                HorizontalDivider(color=CvpmsTokens.Border.copy(alpha=0.75f))
            }
        },
        bottomBar={
            NavigationBar(containerColor=CvpmsTokens.Surface,tonalElevation=0.dp) {
                pinnedItems.forEach{item->NavigationBarItem(selected=selected==item.route,onClick={selected=item.route},icon={Icon(item.icon,item.title)},label={Text(bottomLabel(item.route),maxLines=1)},colors=NavigationBarItemDefaults.colors(selectedIconColor=CvpmsTokens.Navy,selectedTextColor=CvpmsTokens.Navy,indicatorColor=CvpmsTokens.SoftBlue,unselectedIconColor=CvpmsTokens.SecondaryText,unselectedTextColor=CvpmsTokens.SecondaryText))}
                NavigationBarItem(selected=selected !in pinned,onClick={showMore=true},icon={Icon(Icons.Outlined.MoreHoriz,"More options")},label={Text("More")},colors=NavigationBarItemDefaults.colors(selectedIconColor=CvpmsTokens.Navy,selectedTextColor=CvpmsTokens.Navy,indicatorColor=CvpmsTokens.SoftBlue,unselectedIconColor=CvpmsTokens.SecondaryText,unselectedTextColor=CvpmsTokens.SecondaryText))
            }
        },
        containerColor=CvpmsTokens.Background,
    ){padding->
        FeatureScreen(api,selected,role,displayName,Modifier.padding(padding).fillMaxSize(),onNavigate={target->if(items.any{it.route==target})selected=target})
    }
    if(showMore) ModalBottomSheet(onDismissRequest={showMore=false},containerColor=CvpmsTokens.Surface,dragHandle={BottomSheetDefaults.DragHandle(color=CvpmsTokens.Border)}) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal=18.dp).padding(bottom=18.dp)) {
            Text("Workspace menu",style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
            Text("More tools for ${roleLabel(role).lowercase()}",style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText,modifier=Modifier.padding(top=3.dp,bottom=12.dp))
            overflow.forEach{item->NavigationDrawerItem(label={Column{Text(item.title,fontWeight=FontWeight.SemiBold);Text(item.subtitle,style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText)}},selected=selected==item.route,onClick={selected=item.route;showMore=false},icon={Icon(item.icon,null)},modifier=Modifier.padding(vertical=2.dp),colors=NavigationDrawerItemDefaults.colors(selectedContainerColor=CvpmsTokens.SoftBlue,selectedIconColor=CvpmsTokens.Navy,selectedTextColor=CvpmsTokens.Navy,unselectedIconColor=CvpmsTokens.SecondaryText,unselectedTextColor=CvpmsTokens.PrimaryText))}
            HorizontalDivider(Modifier.padding(vertical=10.dp),color=CvpmsTokens.Border)
            NavigationDrawerItem(label={Text("Sign out",fontWeight=FontWeight.SemiBold)},selected=false,onClick={showMore=false;onLogout()},icon={Icon(Icons.Outlined.Logout,null)},colors=NavigationDrawerItemDefaults.colors(unselectedIconColor=CvpmsTokens.Error,unselectedTextColor=CvpmsTokens.Error))
        }
    }
}

private fun nativeNavigationFor(role:String):List<NativeNavItem> = when(role) {
    "ADMIN"->listOf(
        NativeNavItem("dashboard","Dashboard","Community overview",Icons.Outlined.Dashboard),
        NativeNavItem("accounts","User Account Management","Accounts and approvals",Icons.Outlined.PeopleAlt),
        NativeNavItem("residents","Residents","Resident approvals and unit links",Icons.Outlined.PeopleAlt),
        NativeNavItem("units","Resident & Unit Management","Residential units",Icons.Outlined.HomeWork),
        NativeNavItem("visitors","Visitor Record Management","Check-in and check-out",Icons.Outlined.Badge),
        NativeNavItem("preapprovals","Visitor Pre-Approval","Visitor passes",Icons.Outlined.QrCode2),
        NativeNavItem("parcels","Parcel Receiving Management","Received parcels",Icons.Outlined.Inventory2),
        NativeNavItem("collections","Parcel Collection Management","Verified collections",Icons.Outlined.Verified),
        NativeNavItem("notifications","In-App Notifications","Parcel notifications",Icons.Outlined.Notifications),
        NativeNavItem("profile","Profile","Account settings",Icons.Outlined.AccountCircle))
    "GUARD"->listOf(
        NativeNavItem("dashboard","Dashboard","Gate operations",Icons.Outlined.Dashboard),
        NativeNavItem("units","Residential Units","Find the destination unit ID",Icons.Outlined.HomeWork),
        NativeNavItem("visitors","Visitor Record Management","Walk-in and visitor history",Icons.Outlined.Badge),
        NativeNavItem("qrvalidate","Visitor QR Validation","Scan one-time pass",Icons.Outlined.QrCodeScanner),
        NativeNavItem("parcels","Parcel Receiving Management","Receive parcel",Icons.Outlined.Inventory2),
        NativeNavItem("collections","Parcel Collection Management","Verify collection code",Icons.Outlined.Verified),
        NativeNavItem("profile","Profile","Account settings",Icons.Outlined.AccountCircle))
    else->listOf(
        NativeNavItem("dashboard","Home","Your community",Icons.Outlined.Dashboard),
        NativeNavItem("units","My Unit","Your residential unit",Icons.Outlined.HomeWork),
        NativeNavItem("household","Household Members","Shared unit access and invitations",Icons.Outlined.PeopleAlt),
        NativeNavItem("preapprovals","Visitor Pre-Approval","Invite your visitors",Icons.Outlined.QrCode2),
        NativeNavItem("visitors","Visitor Record Management","My visitor history",Icons.Outlined.Badge),
        NativeNavItem("parcels","Parcel Receiving Management","My parcels",Icons.Outlined.Inventory2),
        NativeNavItem("collections","Parcel Collection Management","My collection history",Icons.Outlined.Verified),
        NativeNavItem("profile","Profile","Account settings",Icons.Outlined.AccountCircle))
}
private fun bottomLabel(route:String)=when(route){"dashboard"->"Home";"accounts"->"Accounts";"units"->"Units";"visitors"->"Visitors";"qrvalidate"->"QR scan";"preapprovals"->"Passes";else->route}
private fun roleLabel(role:String)=when(role){"ADMIN"->"ADMINISTRATOR";"GUARD"->"SECURITY GUARD";else->"RESIDENT"}
