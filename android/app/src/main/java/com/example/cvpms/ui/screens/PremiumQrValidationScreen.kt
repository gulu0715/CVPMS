package com.example.cvpms

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.launch

@Composable
fun PremiumQrValidationScreen(api:CvpmsApiClient,message:String,onMessage:(String)->Unit,onRefresh:()->Unit) {
    var token by remember{mutableStateOf("")}
    var busy by remember{mutableStateOf(false)}
    val scope=rememberCoroutineScope()
    val scanPrompt = tx("Scan CVPMS visitor pass")
    val scanCancelledMessage = tx("QR scan cancelled. You can enter the token manually.")
    val launcher=rememberLauncherForActivityResult(ScanContract()){result->if(result.contents!=null)token=result.contents else onMessage(scanCancelledMessage)}
    // Opening this Guard action starts the camera scanner immediately; cancelling returns to manual entry.
    LaunchedEffect(Unit) {
        val options=ScanOptions().apply{setDesiredBarcodeFormats(ScanOptions.QR_CODE);setPrompt(scanPrompt);setBeepEnabled(false);setOrientationLocked(false)}
        launcher.launch(options)
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal=2.dp,vertical=18.dp),verticalArrangement=Arrangement.spacedBy(14.dp)) {
        Column(verticalArrangement=Arrangement.spacedBy(4.dp)) {
            Text(tx("GATE OPERATIONS"),style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.Teal,fontWeight=FontWeight.Bold,letterSpacing=1.sp)
            Text(tx("Validate visitor pass"),style=MaterialTheme.typography.titleLarge,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
            Text(tx("Scan the resident's one-time QR pass. The server checks its approval status, expiry and usage before recording entry."),color=CvpmsTokens.SecondaryText,style=MaterialTheme.typography.bodySmall)
        }
        Card(colors=CardDefaults.cardColors(containerColor=CvpmsTokens.Surface),shape=RoundedCornerShape(18.dp),border=androidx.compose.foundation.BorderStroke(1.dp,CvpmsTokens.Border),elevation=CardDefaults.cardElevation(0.dp)) {
            Column(Modifier.fillMaxWidth().padding(18.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(9.dp)) {
                Surface(color=CvpmsTokens.SoftBlue,shape=RoundedCornerShape(18.dp),modifier=Modifier.size(66.dp)){Icon(Icons.Outlined.QrCodeScanner,null,tint=CvpmsTokens.Blue,modifier=Modifier.padding(17.dp))}
                Text(tx("Scan a one-time visitor pass"),fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
                Text(tx("Only a successful server validation can approve entry. Expired or previously used passes are rejected."),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText)
            }
        }
        if(message.isNotBlank()) PremiumMessageStrip(message)
        OutlinedTextField(token,{token=it},label={Text(tx("QR token / manual code"))},modifier=Modifier.fillMaxWidth(),minLines=2,shape=RoundedCornerShape(13.dp))
        OutlinedButton(modifier=Modifier.fillMaxWidth(),shape=RoundedCornerShape(12.dp),onClick={
            val options=ScanOptions().apply{setDesiredBarcodeFormats(ScanOptions.QR_CODE);setPrompt("Scan CVPMS visitor pass");setBeepEnabled(false);setOrientationLocked(false)}
            launcher.launch(options)
        }){Icon(Icons.Outlined.QrCodeScanner,null);Spacer(Modifier.width(8.dp));Text(tx("Scan QR with camera"))}
        Text(tx("Camera unavailable? Enter the one-time pass token above. Entry is never approved without a successful server response."),style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText)
        Button(enabled=token.isNotBlank()&&!busy,modifier=Modifier.fillMaxWidth().height(52.dp),shape=RoundedCornerShape(12.dp),colors=ButtonDefaults.buttonColors(containerColor=CvpmsTokens.Navy),onClick={
            scope.launch{
                busy=true
                try{
                    val response=api.post("visitor-passes/validate/",jsonObject("token" to token.trim()))
                    onMessage(response.get("message")?.asString?:"Validation response received.")
                    if(response.get("success")?.asBoolean==true){token="";onRefresh()}
                }catch(e:Exception){onMessage(e.message?:"Unable to validate this pass. Check the connection and try again.")}
                busy=false
            }
        }){if(busy)CircularProgressIndicator(Modifier.size(18.dp),strokeWidth=2.dp)else Text(tx("Validate and check in"))}
    }
}
