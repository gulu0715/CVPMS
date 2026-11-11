# CVPMS Android + Supabase — v0.2

这是基于现有 Kotlin / Jetpack Compose MVP 改接 Supabase 的工程版本。保留原有 Android 页面与主要交互，将 Django REST / MariaDB 网络调用替换为 Supabase Auth、PostgREST 和安全 RPC。

> **当前交付状态：源码已整合，尚未在你的 Windows Android Studio 环境完成 Gradle Sync、APK 编译和真机验收。** 本次运行环境没有 Android SDK，而且无法连接 `services.gradle.org` 下载 Gradle 9.6.0，因此不会声称编译通过。

## 当前架构

```text
Android app (Kotlin + Jetpack Compose)
  ├─ Supabase Auth REST
  ├─ PostgREST table reads / RPC business writes
  └─ Android Keystore encrypted access + refresh tokens
             │ HTTPS
             ▼
Supabase project: kungburtizbyaxiifkck (Singapore)
  ├─ Auth
  ├─ PostgreSQL 17
  ├─ 12 public business tables + RLS
  └─ Role / ownership-checked RPC functions
```

应用只使用 `sb_publishable_...` publishable key。**不要把 `sb_secret_...`、`service_role`、数据库密码或 JWT Secret 放入 Android。** Publishable key 是客户端公开标识，不是管理员密钥。

## 文件结构

```text
CVPMS_Android_Supabase_v0.2/
├─ android/                       # 可直接用 Android Studio Open 的工程目录
│  ├─ app/src/main/               # Compose UI、Supabase REST transport、会话安全储存
│  ├─ gradlew / gradlew.bat       # Gradle Wrapper 启动脚本
│  └─ gradle/wrapper/             # Gradle 9.6.0 wrapper JAR + properties
├─ supabase/
│  ├─ first_admin_bootstrap.sql   # 首位 Admin 初始化 SQL
│  ├─ verification.sql           # 只读结构检查
│  └─ migrations/                # 本轮 Android 接入新增的迁移
├─ docs/                          # 表结构、RPC、项目状态与联调说明
└─ legacy-django-reference/       # 原 Django/MariaDB 实现，仅供历史参考，不再运行
```

## 第一次打开前：配置 Supabase publishable key

1. 打开 Supabase Dashboard → 项目 `cvpms-backend` → **Project Settings → API Keys**。
2. 找到 **Publishable key**，复制以 `sb_publishable_` 开头的值。
3. 用文本编辑器打开 `android/local.properties`。Android Studio 第一次打开工程后会自动建立该文件并写入 `sdk.dir`；保留原有 `sdk.dir`，只追加/修改以下两项：

```properties
supabase.url=https://kungburtizbyaxiifkck.supabase.co
supabase.publishableKey=sb_publishable_REPLACE_WITH_YOUR_PROJECT_KEY
```

4. 保存。不要把真实 `local.properties` 发到聊天、GitHub 或公开仓库。

工程会在 `BuildConfig` 中读取这两个值。缺少 publishable key 时 App 会提示配置，不会连接旧 Django API。

## Android Studio 编译步骤

1. 解压整个 ZIP。
2. Android Studio → **Open** → 选择 ZIP 解压后的 `android` 文件夹（不是 `app` 文件夹）。
3. 确认 Android Studio 已安装 Android SDK Platform 35 与 Java 17；Gradle Wrapper 使用 Gradle 9.6.0，AGP 9.4.0。保持本工程现有版本，不要先做版本升级。
4. 检查 `android/local.properties` 中有 `sdk.dir`、`supabase.url`、`supabase.publishableKey`。
5. 点击 **Sync Project with Gradle Files**。
6. 选择 `app` / `debug` Build Variant，再执行 **Build → Make Project** 或 `:app:assembleDebug`。
7. 编译成功后安装到手机进行真机联调。

实际工程配置（以 ZIP 内 Gradle 文件为准）：`compileSdk 35`、`minSdk 26`、`targetSdk 35`、Java 17、AGP 9.4.0、Gradle 9.6.0。不要用旧 README 里的 37/36 数值覆盖这些配置。

## 首次账号与 Admin 初始化

1. 首个使用者在 App 注册 Email、密码、显示名称和电话。
2. Supabase Auth 创建账户后，数据库触发器自动建立 `profiles`，默认 `app_role=resident`、`account_status=pending`。
3. 如果项目开启 Email Confirmation，先完成邮箱确认，再在 App 登录。
4. 打开 Supabase SQL Editor，将 `supabase/first_admin_bootstrap.sql` 中的 `REPLACE_WITH_YOUR_LOGIN_EMAIL` 换成首个账号的 Email，执行一次。
5. 查询应返回一行，显示该账号为 `admin` + `active`。此后用这个账号登录 App。

不要在 SQL、Android 或客户端自行写入 Admin 密码；Admin 初始化 SQL 只调整首位账号的角色/状态。请保留真实登录凭据，不要发给我。

## 推荐验收顺序

1. Admin 登录，建立 Block / Unit。Unit 页面会显示 UUID，Resident 审批时需要填入该 UUID。
2. 另一个 Resident 账号注册后出现在 Account Management：可 **Approve Resident** 并指定主单位；Guard 账号可 **Approve Guard** 成为 Guard（不分配住宅单位）。
3. Primary Resident 创建 Household Invitation；邀请 token 只显示一次。受邀者必须使用被邀请的同一个 Email 注册/登录，然后输入 token 接受共享单位访问。若受邀者账号仍是 Pending，Admin 再使用 **Approve Member** 激活已有家庭成员关系，不会把该账号设成 Primary Resident。
4. Resident 创建 Visitor Pre-Approval；成功后 App 显示 QR。Guard 在 QR Validation 扫描，服务器检查有效期并进行一次性验证。
5. Guard 可登记现场访客和 Check-out。
6. Guard 登记 Parcel 后，App **只显示一次六位 OTP**。请通过安全方式交给住户；服务器保存的是 OTP 哈希，无法重新取回明文 OTP。
7. Guard 输入 OTP 完成领取；错误尝试由服务器记录，第五次错误会触发 15 分钟锁定。

QR/OTP 校验要求联网。此版没有邮件、SMS 或 Push 服务提供商配置，因此包裹通知只在 App 内显示；OTP 由 Guard 安全转交，不能把“已通知”理解为自动邮件/SMS 已送达。

## 已完成的客户端接入

- 保留现有 Compose UI、三类角色导航、二维码生成与扫描、Android Keystore AES-GCM 会话储存。
- 新增 Supabase Auth 注册、密码登录、退出、refresh token 更新及改密码。
- 新增 Supabase profile / dashboard / units / accounts / visitor / preapproval / parcel / collection / in-app notification 查询映射。
- 写操作改为调用项目的角色检查 RPC，不通过 Android 直接写敏感表。
- 增加单次显示 Household Invitation token 与 Parcel OTP。
- Admin 账号列表经受保护 RPC 返回，不开放 `auth.users` 给客户端。
- 删除旧 Django Retrofit API 接口与 Debug cleartext HTTP 例外。
- 增加创建住宅单位、Admin 批准并分配 Primary Resident、批准 Guard，以及批准已接受邀请的家庭成员的客户端动作。

## 已知限制 / 尚未实测

- 目前没有真实 Auth 用户，因此尚未完成 Admin、Guard、Resident 多角色端到端测试。
- 还没有把真实 publishable key 写入这个源码包（你应在本机 `local.properties` 加入）。
- 本次容器无法联网下载 Gradle Wrapper，且没有 Android SDK；没有执行 Gradle Sync、Kotlin Android 编译、APK 构建或实体手机测试。
- 通知仅为 in-app；没有 SMTP / SMS / push 自动送达。
- Household invitation token 是在 App 创建时单次展示，受邀者需要手动输入；此版没有自动发送邀请邮件。
- QR / OTP 关键工作流要求在线，不支持离线核验。
- Realtime publication 已存在于数据库，但此客户端当前采用页面重新加载查询，尚未建立 Realtime WebSocket 订阅或推送。
- 账号恢复、忘记密码、MFA、复杂审计界面、生产级监控与备份恢复演练仍需后续完成。

## 旧 Django/MariaDB 文件

`legacy-django-reference/` 是原始 MVP 的 Django/MariaDB 版本，仅用于查看之前代码和项目历史。当前 Android 不调用它，不需要启动 Django、MariaDB 或运行其迁移脚本。不要把旧后端的 `.env`、数据库备份、密码或本机 `local.properties` 加入新包。
