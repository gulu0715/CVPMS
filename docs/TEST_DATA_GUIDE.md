# CVPMS Development Demo Data Guide

# CVPMS 开发演示数据指南

> **Local development only / 仅供本地开发测试。** These are artificial demonstration identities and records. Never run the seed script against hosted, staging-with-real-users, or production Supabase. / 以下均为模拟账号与资料，严禁在托管正式数据库或含真实用户的环境运行。

## 1. Bootstrap / 初始化

The seed now creates real Supabase Auth users through the local Auth Admin API, then inserts linked profile, Unit, membership, visitor, parcel, share, credential, notification and audit rows. The SQL never writes directly to `auth.users`. / 新版种子会先通过本地 Auth Admin API 建立真正可登录的 Auth 账号，再写入互相关联的账号资料、住宅单位、住户关系、访客、包裹、共享、凭证、通知及审计记录。SQL 不会直接写入 `auth.users`。

1. Start a fresh local stack: `supabase start`.
2. Read local environment variables: `supabase status -o env`.
3. Export the local `API_URL` as `SUPABASE_URL`, `SERVICE_ROLE_KEY` as `SUPABASE_SERVICE_ROLE_KEY`, and `DB_URL` as `DATABASE_URL`.
4. Run: `bash supabase/seed_demo_data.sh`.

The script refuses any Supabase API URL except `http://127.0.0.1:...` or `http://localhost:...`, and independently rejects any PostgreSQL connection string whose host is not `127.0.0.1` or `localhost`. It requires `curl`, `jq` and `psql`. Newly created accounts use the local-only password below. Existing Auth accounts are not silently reset; they keep their current passwords. / 脚本只接受本机 localhost 地址，并会拒绝其他 Supabase URL；需要 `curl`、`jq` 与 `psql`。新建账号使用下方本地密码，已经存在的账号不会被自动改密。

## 2. Demo login accounts / 演示登录账号

All emails end in `@cvpms.test`. Newly created users share this local-only password:

`CVPMS-Demo-Only-2026!`

| Role / 角色 | Login email / 登录邮箱 | Display name / 显示名称 |
|---|---|---|
| Admin / 管理员 | `admin@cvpms.test` | Carmen Lee |
| Guard / 保安 | `guard@cvpms.test` | Daniel Rahman |
| Resident / 住户 | `alicia.tan@cvpms.test` | Alicia Tan |
| Resident / 住户 | `brandon.lim@cvpms.test` | Brandon Lim |
| Resident / 住户 | `chloe.ng@cvpms.test` | Chloe Ng |
| Resident / 住户 | `darren.wong@cvpms.test` | Darren Wong |
| Resident / 住户 | `evelyn.goh@cvpms.test` | Evelyn Goh |
| Resident / 住户 | `farid.aziz@cvpms.test` | Farid Aziz |
| Suspended Resident / 已暂停住户 | `grace.chan@cvpms.test` | Grace Chan |

These are independent Auth identities, not one shared family login. Admin and Guard have no Unit membership. All Resident memberships use the same `member` value; there is no Primary / Member privilege hierarchy. Grace has a suspended account and an active membership row to test account-status handling and Admin removal. / 每位住户都是独立 Auth 账号，不共用家庭登录；Admin 与 Guard 不关联住宅单位。住户关系统一为 `member`，不再存在 Primary / Member 权限等级。Grace 的账号处于暂停状态，用于测试管理操作。

## 3. Residential directory and Unit Access Keys / 住宅单位与访问密钥

The seed creates 24 active homes:

- Maple Residences Block A, B and C / A、B、C 三栋
- Floors 1–4 / 每栋 1 至 4 楼
- Two homes per floor / 每层两个单位（F1-U1、F1-U2 等）

Demo Resident membership / 住户所属单位：

| Unit / 单位 | Residents / 住户 |
|---|---|
| Block A / Floor 1 / F1-U1 | Alicia Tan, Brandon Lim, Chloe Ng |
| Block A / Floor 1 / F1-U2 | Darren Wong |
| Block B / Floor 1 / F1-U1 | Evelyn Goh, Farid Aziz |
| Block B / Floor 1 / F1-U2 | Grace Chan (suspended / 已暂停) |

Every Unit has a deterministic 32-character local test key. Pattern: `CVPMS` + block letter + floor number + unit letter + 24 zeroes. For example:

- Block A / Floor 1 / F1-U1: `CVPMSA1A000000000000000000000000`
- Block A / Floor 1 / F1-U2: `CVPMSA1B000000000000000000000000`
- Block B / Floor 1 / F1-U1: `CVPMSB1A000000000000000000000000`
- Block C / Floor 4 / F4-U2: `CVPMSC4B000000000000000000000000`

The exact full pattern for every home is generated from the same formula. Keys are stored as bcrypt hashes only. The SQL seed creates a missing active key once; rerunning the same seed does not rotate an existing key. Use `bash supabase/dev_unit_access_keys.sql` only when you intentionally want to rotate all demo Unit keys. / 每个单位都有符合当前 App 16/32 字符校验的本地测试密钥；数据库只保存 bcrypt hash。重复运行主种子不会反复轮换密钥。只有明确要重置演示密钥时才运行独立脚本。

**Do not reuse any demo key in a real environment. Production keys must remain cryptographically random, Unit-bound and disclosed only once by the Admin workflow.**

## 4. Visitor scenarios / 访客流程资料

- Approved pass for Alicia: Michael Chen, vehicle `VBS 2486`, phone `012-620-4811`.
- Pending pre-approval for Brandon: Nur Aisyah, vehicle `VCP 7310`.
- Expired pre-approval for Evelyn: Jonathan Lee, vehicle `WXY 1902`.
- A checked-in walk-in visitor is assigned to Darren's Unit.
- A completed QR visit is linked to Alicia's approved pass.

Local QR test token for the approved pass:

`CVPMS-DEMO-QR-ALICIA-2026`

It is hashed in `visitor_passes`; use it only against this disposable local database. A successful validation is one-time. / 已批准通行证的本地 QR 测试 token 仅供本地数据库使用，验证成功后应无法重复使用。

## 5. Parcel privacy and collection scenarios / 包裹隐私与领取流程资料

The seed includes interconnected scenarios rather than unassigned placeholder rows:

| Scenario / 场景 | Owner / 所有人 | Share / 共享对象 | State / 状态 |
|---|---|---|---|
| J&T parcel `JTDEMO260001` | Alicia | Brandon (active delegate / 有效代领人) | Awaiting collection / 等待领取 |
| Pos Laju parcel `PLDEMO260002` | Evelyn | None / 无 | Awaiting collection / 等待领取 |
| DHL parcel `DHDEMO260003` | Unassigned / 未分配 | None / 无 | Staff-only received / 仅工作人员可见 |
| Ninja Van parcel `NVDEMO260004` | Chloe | None / 无 | Collected / 已领取 |
| Flash Express parcel `FXDEMO260005` | Farid | None / 无 | Returned / 已退回 |

Fixed local OTP test codes (the database stores only bcrypt hashes):

- Alicia (Owner): `246810`
- Brandon (Delegate): `135790`
- Evelyn (Owner): `654321`

These demo credentials have a longer local fixture expiry for repeatable testing. In normal use, Residents generate their own personal OTP in the app; OTP expiry and one-time use are enforced by server-side RPCs. Never put OTP plaintext into notifications or use these codes outside local test data.

Expected privacy checks / 预期隐私结果:

1. Alicia sees the J&T parcel under **My Parcels** and gets its notification.
2. Brandon sees that parcel under **Shared With Me** and has a separate Delegate OTP.
3. Chloe and Darren cannot see Alicia's parcel just because they share the same Unit or live in another Unit.
4. Evelyn sees only her own Pos Laju parcel.
5. The unassigned DHL parcel is visible to staff only, has no Resident notification and has no collection credential.
6. Chloe's completed collection history records Chloe as `collected_by` and Daniel (Guard) as `verified_by`.
7. Revoking Brandon's share must immediately remove his parcel access and revoke his unused Delegate credential without deleting completed history.

## 6. Screens populated / 已填充的页面

The local fixture set supplies data for:

- User Account Management: Admin, Guard, active Residents and one suspended Resident.
- Resident & Unit Management: 24 Units, membership counts and active Unit Keys.
- Household Members: independent Residents linked to the same Unit.
- Visitor Record Management: active walk-in and completed QR visit.
- Visitor Pre-Approval: approved, pending and expired examples.
- Parcel Receiving: assigned parcels and a staff-only Unassigned parcel.
- Parcel Collection: awaiting handovers and completed history.
- In-App Notifications: owner-only parcel notice, Delegate share notice and another Owner's notice.
- Dashboard: role-specific totals from the same relational data.

This provides demo content for list and detail cards. It does not replace a full workflow test: use the in-app Register Visitor, Create Pass, Receive Parcel, Share, Generate OTP, Verify OTP and Revoke Share actions to exercise server mutations. / 这些资料可填充各主要模块列表与首页统计；要验证实际写入流程，仍需使用 App 内的登记、共享、OTP 验证及撤销等操作。

## 7. Cleanup / 清理

No automatic cleanup is performed. Review dependencies first. For a fully clean test state, use a disposable local Supabase database and run `supabase db reset`, then run the bootstrap script again. Never use a broad delete against a shared database. / 不会自动执行删除；需要干净环境时，请在可抛弃的本地数据库运行 `supabase db reset` 后再重新初始化。不要对共享数据库执行无范围限制的删除。
