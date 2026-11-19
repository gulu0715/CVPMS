package com.example.cvpms

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Inbox
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonObject

@Composable
fun PremiumMessageStrip(message:String) {
    Surface(color=CvpmsTokens.SoftBlue,shape=RoundedCornerShape(12.dp),modifier=Modifier.fillMaxWidth()) {
        Row(Modifier.padding(horizontal=13.dp,vertical=11.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)) {
            Icon(Icons.Outlined.Info,null,tint=CvpmsTokens.Blue,modifier=Modifier.size(18.dp))
            Text(tx(message),Modifier.weight(1f),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.Navy)
        }
    }
}

@Composable
fun PremiumEmptyState(title:String,detail:String,onRetry:()->Unit) {
    Card(modifier=Modifier.fillMaxWidth(),colors=CardDefaults.cardColors(containerColor=CvpmsTokens.Surface),shape=RoundedCornerShape(18.dp),border=BorderStroke(1.dp,CvpmsTokens.Border),elevation=CardDefaults.cardElevation(0.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp,vertical=28.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(9.dp)) {
            Surface(color=CvpmsTokens.SoftBlue,shape=RoundedCornerShape(16.dp),modifier=Modifier.size(54.dp)){Icon(Icons.Outlined.Inbox,null,modifier=Modifier.padding(15.dp),tint=CvpmsTokens.Blue)}
            Text(tx(title),style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
            Text(tx(detail),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText)
            OutlinedButton(onClick=onRetry,shape=RoundedCornerShape(11.dp)){Icon(Icons.Outlined.Refresh,null);Spacer(Modifier.width(6.dp));Text(tx("Refresh data"))}
        }
    }
}

@Composable
fun PremiumStatusBadge(value:String) {
    val state=value.uppercase()
    val (bg,fg)=when {
        state in setOf("ACTIVE","COLLECTED","CHECKED_OUT","SENT","USED","ACCEPTED")->CvpmsTokens.SoftTeal to CvpmsTokens.Success
        state.contains("PENDING")||state=="AWAITING_COLLECTION"->CvpmsTokens.SoftAmber to CvpmsTokens.Warning
        state.contains("REJECT")||state.contains("FAIL")||state.contains("EXPIRED")||state.contains("CANCEL")||state=="SUSPENDED"->CvpmsTokens.SoftRed to CvpmsTokens.Error
        else->CvpmsTokens.SoftBlue to CvpmsTokens.Blue
    }
    Surface(color=bg,contentColor=fg,shape=RoundedCornerShape(50)){Text(tx(value.replace('_',' ').lowercase().replaceFirstChar{it.uppercase()}),Modifier.padding(horizontal=10.dp,vertical=5.dp),style=MaterialTheme.typography.labelSmall,fontWeight=FontWeight.SemiBold,maxLines=1)}
}

@Composable
fun PremiumDataRecordCard(item:JsonObject,route:String,role:String,onAction:(String)->Unit,onRevealUnitKey:(String,(String)->Unit)->Unit) {
    val title=when(route) {
        "accounts"->item.get("display_name")?.asString?:item.get("email")?.asString?:tx("Account")
        "units"->item.get("unit_code")?.asString?:tx("Residential unit")
        "residents"->item.get("display_name")?.asString?:item.get("email")?.asString?:tx("Resident")
        "household"->item.get("display_name")?.asString?:tx("Resident")
        "visitors"->item.get("visitor_name")?.asString?:tx("Visitor")
        "preapprovals"->item.get("visitor_name")?.asString?:tx("Visitor pass")
        "parcels"->item.get("recipient_name")?.asString?:item.get("courier_company")?.asString?:tx("Parcel")
        "collections"->item.get("recipient_name")?.asString?:tx("Collection")
        "notifications"->item.get("title")?.asString?:tx("Parcel notification")
        else->item.get("display_name")?.asString?:tx("Record")
    }
    val keys=when(route) {
        "accounts"->listOf("email","role","status")
        "units"->listOf("block","unit_number","member_count","status")
        "residents"->listOf("email","phone","status","units")
        "household"->listOf("unit_code","membership_role")
        "visitors"->listOf("unit_code","vehicle_plate","purpose","status","checked_in_at","checked_out_at")
        "preapprovals"->listOf("unit_code","visitor_phone","purpose","status","expected_at","expires_at")
        "parcels"->listOf("unit_code","courier_company","tracking_number","description","status","notification_status","received_at")
        "collections"->listOf("parcel_id","unit_code","guard_name","collected_at")
        "notifications"->listOf("parcel_id","message","status","created_at")
        else->item.keySet().toList().take(5)
    }
    val status=item.get("status")?.takeUnless{it.isJsonNull}?.asString?:item.get("notification_status")?.takeUnless{it.isJsonNull}?.asString
    val initials=title.trim().split(Regex("\\s+")).filter{it.isNotBlank()}.take(2).mapNotNull{it.firstOrNull()?.uppercase()}.joinToString("").ifBlank{"CV"}
    Card(colors=CardDefaults.cardColors(containerColor=CvpmsTokens.Surface),shape=RoundedCornerShape(18.dp),border=BorderStroke(1.dp,CvpmsTokens.Border),elevation=CardDefaults.cardElevation(0.dp)) {
        Column(Modifier.fillMaxWidth().padding(16.dp),verticalArrangement=Arrangement.spacedBy(11.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(11.dp)) {
                Surface(color=CvpmsTokens.SoftBlue,shape=RoundedCornerShape(13.dp),modifier=Modifier.size(42.dp)){Box(contentAlignment=Alignment.Center){Text(initials,color=CvpmsTokens.Blue,fontWeight=FontWeight.Bold,style=MaterialTheme.typography.labelLarge)}}
                Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(2.dp)) {
                    Text(title,style=MaterialTheme.typography.titleSmall,fontWeight=FontWeight.Bold,color=CvpmsTokens.PrimaryText)
                    Text(tx(recordContext(route,role)),style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText,maxLines=1)
                }
                if(!status.isNullOrBlank()) PremiumStatusBadge(status)
            }
            val display=keys.filter{it!="status"&&item.get(it)!=null&&!item.get(it).isJsonNull}
            val accessKeyStatus = item.get("has_active_access_key")?.takeUnless { it.isJsonNull }
            val unitId = item.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
            val unitKeyVersion = item.get("unit_key_version")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
            val revealedUnitKey = remember(unitId, unitKeyVersion) { mutableStateOf("") }
            val unitKeyVisible = remember(unitId, unitKeyVersion) { mutableStateOf(false) }
            val unitKeyLoading = remember(unitId, unitKeyVersion) { mutableStateOf(false) }
            if(display.isNotEmpty()) {
                HorizontalDivider(color=CvpmsTokens.Border.copy(alpha=0.75f))
                display.forEach{key->
                    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.Top) {
                        Text(tx(key.replace('_',' ').replaceFirstChar{it.uppercase()}),Modifier.weight(0.42f),style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText)
                        val rawValue = runCatching { item.get(key).asString }.getOrDefault(item.get(key).toString())
                        val localizedValue = when (rawValue.lowercase()) {
                            "admin" -> tx("ADMIN")
                            "guard" -> tx("GUARD")
                            "resident" -> tx("RESIDENT")
                            "member" -> tx("Member")
                            "primary" -> tx("Member")
                            "active" -> tx("Active")
                            "inactive" -> tx("Inactive")
                            "suspended" -> tx("Suspended")
                            "pending" -> tx("Pending")
                            "pending_approval" -> tx("Pending Approval")
                            "awaiting_collection" -> tx("Awaiting Collection")
                            "collected" -> tx("Collected")
                            "checked_in" -> tx("Checked In")
                            "checked_out" -> tx("Checked Out")
                            "notified" -> tx("Notified")
                            "returned" -> tx("Returned")
                            "expired" -> tx("Expired")
                            "cancelled" -> tx("Cancelled")
                            "approved" -> tx("Approved")
                            "rejected" -> tx("Rejected")
                            "revoked" -> tx("Revoked")
                            "used" -> tx("Used")
                            "read" -> tx("Read")
                            "unread" -> tx("Unread")
                            else -> rawValue
                        }
                        Text(localizedValue,Modifier.weight(0.58f),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.PrimaryText,fontWeight=FontWeight.Medium)
                    }
                    // Keep the key directly below the resident count, masked until the Admin taps Show.
                    if(route=="units" && role=="ADMIN" && key=="member_count" && accessKeyStatus?.asBoolean==true && unitId.isNotBlank()) {
                        Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                            Text(tx("Unit Access Key","住宅访问密钥"),Modifier.weight(0.42f),style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText)
                            Row(Modifier.weight(0.58f),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)) {
                                Text(
                                    if(unitKeyVisible.value) revealedUnitKey.value else "********",
                                    Modifier.weight(1f),
                                    style=MaterialTheme.typography.bodySmall,
                                    color=CvpmsTokens.PrimaryText,
                                    fontWeight=FontWeight.Medium
                                )
                                TextButton(
                                    enabled=!unitKeyLoading.value,
                                    onClick={
                                        if(unitKeyVisible.value) {
                                            unitKeyVisible.value=false
                                        } else if(revealedUnitKey.value.isNotBlank()) {
                                            unitKeyVisible.value=true
                                        } else {
                                            unitKeyLoading.value=true
                                            onRevealUnitKey(unitId) { keyValue ->
                                                revealedUnitKey.value=keyValue
                                                unitKeyLoading.value=false
                                                unitKeyVisible.value=keyValue.isNotBlank()
                                            }
                                        }
                                    },
                                    contentPadding=PaddingValues(horizontal=7.dp,vertical=0.dp)
                                ) {
                                    Text(when {
                                        unitKeyLoading.value -> tx("Loading…","读取中…")
                                        unitKeyVisible.value -> tx("Hide","隐藏")
                                        else -> tx("Show","显示")
                                    },fontWeight=FontWeight.SemiBold)
                                }
                            }
                        }
                    }
                }
            }
            if(route=="parcels"&&role=="RESIDENT"&&item.get("is_shared_with_me")?.asBoolean==true) {
                Text(tx("Shared with you by a household member. You may collect this parcel using your own delegated OTP.",
                    "家庭成员已与你共享此包裹。你可以使用自己的代领 OTP 领取。"),
                    style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.Teal)
            }
            if(route=="parcels"&&role=="RESIDENT"&&item.get("is_owner")?.asBoolean==true&&!item.get("share_id")?.asString.isNullOrBlank()) {
                Text(tx("This parcel has an active household share.",
                    "此包裹目前已共享给家庭成员。"),
                    style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.Teal)
            }
            val state=item.get("status")?.takeUnless{it.isJsonNull}?.asString.orEmpty()
            val actions=mutableListOf<Pair<String,String>>()
            if(route=="accounts"&&role=="ADMIN"&&state=="ACTIVE") actions+="Deactivate" to "deactivate"
            if(route=="accounts"&&role=="ADMIN"&&state=="SUSPENDED") actions+="Reactivate" to "activate"
            if(route=="residents"&&role=="ADMIN"&&state in setOf("ACTIVE","SUSPENDED")&&
                !item.get("unit_id")?.asString.isNullOrBlank()&&(item.get("active_unit_count")?.asInt ?: 0)==1
            ) actions+="Remove from Unit" to "remove_resident_from_unit"
            if(route=="units"&&role=="ADMIN"&&state=="ACTIVE") actions+="Deactivate unit" to "unit_deactivate"
            if(route=="units"&&role=="ADMIN"&&item.get("has_active_access_key")?.takeUnless{it.isJsonNull}?.asBoolean==true) actions+="Rotate Unit Access Key" to "rotate_unit_key"
            if(route=="units"&&role=="ADMIN"&&item.get("has_active_access_key")?.takeUnless{it.isJsonNull}?.asBoolean==true) actions+="Revoke Unit Access Key" to "revoke_unit_key"
            if(route=="units"&&role=="ADMIN"&&item.get("has_active_access_key")?.takeUnless{it.isJsonNull}?.asBoolean==false) actions+="Generate Unit Access Key" to "rotate_unit_key"
            if(route=="units"&&role=="ADMIN"&&state=="INACTIVE") actions+="Activate unit" to "unit_activate"
            if(route=="visitors"&&role=="GUARD"&&state=="CHECKED_IN") actions+="Check out" to "checkout"
            if(route=="preapprovals"&&role=="RESIDENT"&&state=="ACTIVE") actions+="Cancel pass" to "cancel_pass"
            if(route=="collections"&&role=="GUARD"&&state=="AWAITING_COLLECTION") actions+="Verify OTP" to "verify_collection"
            if(route=="parcels"&&role=="RESIDENT"&&state=="AWAITING_COLLECTION") {
                actions+="Generate my collection OTP" to "generate_parcel_otp"
            }
            if(route=="parcels"&&role in setOf("ADMIN","GUARD")&&item.get("recipient_user_id")?.asString.isNullOrBlank()&&state=="AWAITING_COLLECTION") {
                actions+="Assign parcel Owner" to "assign_parcel_owner"
            }
            if(route=="parcels"&&role=="RESIDENT"&&item.get("is_owner")?.asBoolean==true&&state=="AWAITING_COLLECTION") {
                actions+="Share with household member" to "share_parcel"
                if((item.get("active_share_count")?.asInt ?: 0)>0) actions+="Manage shared access" to "manage_parcel_shares"
            }
            if(actions.isNotEmpty()) {
                HorizontalDivider(color=CvpmsTokens.Border.copy(alpha=0.75f))
                Column(verticalArrangement=Arrangement.spacedBy(2.dp)) {
                    actions.forEach{(label,action)->
                        TextButton(onClick={onAction(action)},colors=ButtonDefaults.textButtonColors(contentColor=if(action in setOf("reject","deactivate","unit_deactivate","revoke_unit_key","cancel_pass","revoke_parcel_share","remove_resident_from_unit")) CvpmsTokens.Error else CvpmsTokens.Blue),contentPadding=PaddingValues(horizontal=8.dp,vertical=2.dp)){Text(tx(label),fontWeight=FontWeight.SemiBold)}
                    }
                }
            }
        }
    }
}

private fun recordContext(route:String,role:String)=when(route) {
    "accounts"->"Account access and roles";"residents"->"Resident membership";"units"->"Residential unit record"
    "household"->"Shared household access";"visitors"->if(role=="GUARD")"Gate visitor record" else "Visitor history for your unit"
    "preapprovals"->"One-time visitor pass";"parcels"->"Parcel receiving record";"collections"->"Parcel handover history"
    "notifications"->"In-app parcel notification";else->"Community record"
}
