# CVPMS Local Test Fixtures Guide

# CVPMS 本地测试资料指南

CVPMS Android 前端不提供任何「初始化演示帐号与数据」按钮，也不会在启动、登录或页面加载时自动创建或修改用户。

The hosted CVPMS database is managed through normal application workflows. Resident accounts join a Unit using its Unit Access Key; household members remain independent accounts with equal membership rights. Admin and Guard accounts are not assigned to residential Units.

线上 CVPMS 数据只通过正常业务流程维护：住户使用 Unit Access Key 加入单位；同一 Unit 下的独立 Resident 账号构成一个家庭。所有家庭成员权限相同，不存在 Primary / Member 等级；Admin 与 Guard 不属于任何住户家庭。

## Local CI fixtures / 本地 CI 测试资料

GitHub Actions uses the disposable local Supabase stack to create repeatable test identities and business records. The helper script is restricted to localhost and refuses hosted Supabase URLs.

GitHub Actions 只在临时本地 Supabase 环境建立测试账号与业务资料。脚本只允许 localhost，拒绝线上 Supabase URL。

```bash
supabase start
eval "$(supabase status -o env)"
export SUPABASE_URL="$API_URL"
export SUPABASE_SERVICE_ROLE_KEY="$SERVICE_ROLE_KEY"
export DATABASE_URL="$DB_URL"
bash supabase/seed_demo_data.sh
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/verify_demo_seed.sql
```

### Guard test login / Guard 测试登录

For a fresh local Supabase fixture, use:

| Field | Value |
|---|---|
| Role | Guard |
| Email | `guard@cvpms.test` |
| Password | `CVPMS-Demo-Only-2026!` |
| Profile status | Active |

All local demo accounts use the same password. Set `CVPMS_DEMO_PASSWORD` before running the seed script to choose another value. The script now resets existing local demo accounts to that password on every run, so the credentials stay repeatable.

**Hosted-project warning:** the hosted database may contain a Guard profile with the same email, but its password hash cannot be read back from PostgreSQL. Do not assume that the local demo password is also the hosted password. To sign into the hosted APK, an authorized project administrator must set/reset that Auth user's password through the Supabase Auth Admin API. Never put the service-role key in the Android app.

**线上环境提醒：**线上数据库可能已经有同名 Guard 账号，但 PostgreSQL 只保存密码哈希，不能反查明文密码。不要假设线上账号也使用本地演示密码。要登录连接线上 Supabase 的 APK，必须由有权限的项目管理员通过 Supabase Auth Admin API 为该账号设置/重置密码。绝不能把 service-role key 放进 Android App。

Local fixtures are for automated tests only. They are not an in-app feature and must not be run against the hosted student-project database.

本地 fixture 只供自动化测试使用，不属于 App 功能，也不得用于线上学生项目数据库。

## Household model / 家庭数据模型

- One active Unit membership links one independent Resident account to a residential Unit.
- Multiple active Resident accounts in the same Unit are household members.
- Every household member has an equal role; there is no household owner or primary resident.
- Parcel visibility is private by default. Sharing a Unit does not automatically share parcels; the parcel owner must explicitly share an individual parcel.

- 一个 active Unit membership 将一个独立住户账号关联至一个住宅单位。
- 同一 Unit 下的多个 active Resident 账号构成家庭成员。
- 家庭成员权限平等，不设置户主或主要住户。
- 包裹默认保持私有；同住一个 Unit 不代表自动共享包裹，必须由包裹所有者逐个授权共享。
