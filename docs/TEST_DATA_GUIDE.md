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
