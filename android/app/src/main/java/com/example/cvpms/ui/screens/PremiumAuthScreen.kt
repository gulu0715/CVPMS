package com.example.cvpms

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.HomeWork
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonObject
import kotlinx.coroutines.launch

@Composable
fun PremiumAuthScreen(api:CvpmsApiClient,store:SecureSessionStore,onSignedIn:(JsonObject)->Unit,externalMessage:String,onMessage:(String)->Unit) {
    var registerMode by remember{mutableStateOf(false)}
    var email by remember{mutableStateOf("")}
    var password by remember{mutableStateOf("")}
    var name by remember{mutableStateOf("")}
    var phone by remember{mutableStateOf("")}
    var busy by remember{mutableStateOf(false)}
    var message by remember{mutableStateOf(externalMessage)}
    val scope=rememberCoroutineScope()
    Column(Modifier.fillMaxSize().background(CvpmsTokens.Background).verticalScroll(rememberScrollState()).padding(horizontal=24.dp,vertical=28.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
        Column(Modifier.fillMaxWidth().widthIn(max=440.dp),verticalArrangement=Arrangement.spacedBy(22.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(12.dp)) {
                Surface(color=CvpmsTokens.Navy,shape=RoundedCornerShape(15.dp),modifier=Modifier.size(48.dp)){Icon(Icons.Outlined.HomeWork,null,tint=Color.White,modifier=Modifier.padding(12.dp))}
                Column(verticalArrangement=Arrangement.spacedBy(2.dp)){Text("CVPMS",fontSize=21.sp,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy,letterSpacing=(-0.4).sp);Text("COMMUNITY SERVICES",style=MaterialTheme.typography.labelSmall,color=CvpmsTokens.SecondaryText,letterSpacing=1.1.sp)}
            }
            Card(modifier=Modifier.fillMaxWidth(),shape=RoundedCornerShape(24.dp),colors=CardDefaults.cardColors(containerColor=CvpmsTokens.Surface),border=androidx.compose.foundation.BorderStroke(1.dp,CvpmsTokens.Border),elevation=CardDefaults.cardElevation(0.dp)) {
                Column(Modifier.fillMaxWidth().padding(22.dp),verticalArrangement=Arrangement.spacedBy(15.dp)) {
                    Column(verticalArrangement=Arrangement.spacedBy(5.dp)){Text(if(registerMode)"Create your account" else "Welcome back",style=MaterialTheme.typography.headlineSmall,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy);Text(if(registerMode)"Register as a resident. Your account will be reviewed by community management." else "Sign in to continue to your community workspace.",style=MaterialTheme.typography.bodyMedium,color=CvpmsTokens.SecondaryText)}
                    if(registerMode){
                        OutlinedTextField(name,{name=it},label={Text("Full name")},modifier=Modifier.fillMaxWidth(),singleLine=true,shape=RoundedCornerShape(13.dp))
                        OutlinedTextField(phone,{phone=it},label={Text("Phone (optional)")},modifier=Modifier.fillMaxWidth(),singleLine=true,shape=RoundedCornerShape(13.dp),keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Phone))
                    }
                    OutlinedTextField(email,{email=it},label={Text("Email address")},modifier=Modifier.fillMaxWidth(),singleLine=true,shape=RoundedCornerShape(13.dp),keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Email))
                    OutlinedTextField(password,{password=it},label={Text("Password")},modifier=Modifier.fillMaxWidth(),singleLine=true,shape=RoundedCornerShape(13.dp),visualTransformation=PasswordVisualTransformation(),keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Password))
                    if(message.isNotBlank()) PremiumMessageStrip(message)
                    Button(enabled=!busy&&email.isNotBlank()&&password.isNotBlank()&&(!registerMode||name.isNotBlank()),modifier=Modifier.fillMaxWidth().height(52.dp),shape=RoundedCornerShape(13.dp),colors=ButtonDefaults.buttonColors(containerColor=CvpmsTokens.Navy),onClick={
                        scope.launch{
                            busy=true;message=""
                            try{
                                if(registerMode){
                                    val response=api.post("auth/register/",jsonObject("email" to email.trim(),"password" to password,"display_name" to name.trim(),"phone" to phone.trim()))
                                    if(response.get("success")?.asBoolean==true){message=response.get("message")?.asString?:"Registration submitted. Wait for administrator approval.";registerMode=false}else message=response.get("message")?.asString?:"Registration was not accepted."
                                }else{
                                    val response=api.post("auth/login/",jsonObject("email" to email.trim(),"password" to password))
                                    if(response.get("success")?.asBoolean==true){
                                        val data=response.getAsJsonObject("data")
                                        store.save(data.get("access").asString,data.get("refresh").asString)
                                        val me=api.get("auth/me/")
                                        if(me.get("success")?.asBoolean==true)onSignedIn(me.getAsJsonObject("data"))else{store.clear();message=me.get("message")?.asString?:"Unable to load your profile."}
                                    }else message=response.get("message")?.asString?:"Sign in was not successful."
                                }
                            }catch(e:Exception){message=e.message?:"Unable to reach CVPMS. Check your internet connection."}
                            busy=false
                        }
                    }){if(busy)CircularProgressIndicator(Modifier.size(19.dp),strokeWidth=2.dp,color=Color.White)else Text(if(registerMode)"Submit registration" else "Sign in",fontWeight=FontWeight.SemiBold)}
                    TextButton(onClick={registerMode=!registerMode;message=""},modifier=Modifier.fillMaxWidth()){Text(if(registerMode)"Already registered? Sign in" else "New resident? Register here",color=CvpmsTokens.Blue)}
                }
            }
            Text("A shared workspace for residents, security guards and administrators.",style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText)
        }
    }
}
