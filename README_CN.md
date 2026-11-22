# CVPMS — 社区访客与包裹管理系统

唯一正式代码来源：GitHub main。

CVPMS 是 Kotlin + Jetpack Compose 原生 Android 应用，使用 Supabase Auth、PostgreSQL、PostgREST、RPC、Edge Functions 和 RLS。

## 当前业务规则

- Admin 创建 Unit，服务器自动生成 Unit Access Key。
- Resident 使用个人资料和有效 Unit Access Key 独立注册。多人可以使用同一个 Key，注册完成立即成为同一 Unit 的 Active Member。
- 同一个 Unit 的所有 Resident 权限平等。不存在户主、Primary/Secondary、邀请、接受邀请 Token 或 Resident 管理其他成员。
- Household Members 只读展示同 Unit 的其他有效 Resident。移除住户由 Admin 执行 Remove Resident from Unit。
- 同一个 Unit 不会自动共享私人包裹。包裹默认属于一个 Owner；Owner 可逐个共享，并可撤销。
- Visitor QR 必须通过服务器检查批准状态、有效期和一次性使用。
- Owner / Delegate 各自用自己的登录会话产生私人 OTP。Guard 不会收到 Owner 的 OTP 明文。

## 固定模块

1. User Account Management
2. Resident & Unit Management
3. Visitor Record Management
4. Visitor Pre-Approval Management
5. Parcel Receiving Management
6. Parcel Collection Management

## 三项 Unique Features

1. Independent Household Accounts & Privacy-First Parcel Sharing
2. QR-Based Visitor Pass with Expiry & One-Time Validation
3. OTP-Based Parcel Collection Verification with Delegated Pickup

## 当前开发依据

- AGENTS.md：AI / 开发者必须遵守的项目规则。
- docs/CONFIRMED_CHANGE_SPEC_2026-11-16.md：用户确认的产品规则。
- docs/ARCHITECTURE.md：当前架构。
- docs/IMPLEMENTATION_STATUS.md：已验证状态和剩余工作。
- docs/ACCEPTANCE_TESTS.md：Admin、Guard、Resident 验收流程。
- docs/RPC_REFERENCE.md：当前支持的后端接口。
- docs/DATABASE_ERD.md：当前数据库模型。

历史 PR、旧 handoff、旧 Migration 和旧聊天只用于追溯，不是当前需求。当前没有活动中的 Django / MariaDB 后端。

## 编译

需要 JDK 17、Android SDK Platform 35 和本机 Supabase publishable key。在 android/local.properties 中设置：

~~~properties
supabase.url=https://kungburtizbyaxiifkck.supabase.co
supabase.publishableKey=sb_publishable_REPLACE_WITH_YOUR_PROJECT_KEY
~~~

仅使用 publishable key。绝不能把 service-role / secret key、数据库密码或 OTP 明文放进 Android、资源文件或 Git。

~~~bash
cd android
./gradlew clean testDebugUnitTest assembleDebug
~~~

CI 另外执行 Deno 检查、本地 Supabase clean rebuild、fixture 验证、pgTAP、数据库 lint、APK 构建和 SHA-256。CI 通过不等于实体手机验收通过。

本地 fixture 只可运行于 disposable localhost Supabase，详情见 docs/TEST_DATA_GUIDE.md。
