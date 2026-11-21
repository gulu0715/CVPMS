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

### Available sign-in profiles / 可登录角色

The local environment includes one Admin, one Guard and seven active Residents. All use the password above.

| Role | Email | Unit |
|---|---|---|
| Admin | `admin@cvpms.test` | Management Office |
| Guard | `guard@cvpms.test` | Gatehouse |
| Resident | `alicia.tan@cvpms.test` | Block A · F1-U1 |
| Resident | `brandon.lim@cvpms.test` | Block A · F1-U1 |
| Resident | `chloe.ng@cvpms.test` | Block A · F1-U1 |
| Resident | `darren.wong@cvpms.test` | Block A · F1-U2 |
| Resident | `evelyn.goh@cvpms.test` | Block B · F1-U1 |
| Resident | `farid.aziz@cvpms.test` | Block B · F1-U1 |
| Resident | `grace.chan@cvpms.test` | Block B · F1-U2 |

### Scenario coverage / 业务场景覆盖

| Area | Included scenarios |
|---|---|
| Accounts and Units | Admin, Guard, active Residents, shared Units with equal memberships, vacant Units and one inactive Unit |
| Visitor Pre-Approval | Upcoming approved passes, pending requests, rejected requests, cancelled requests and expired passes |
| Visitor Records | QR and walk-in entry, multiple active visits, completed visits, visitor phone/vehicle/purpose and Guard check-out |
| Parcel Receiving | Owner-assigned parcels, staff-only unassigned parcels, multiple couriers, tracking references and received/notified/collected/returned statuses |
| Parcel Privacy | Private Owner parcels for Alicia, Chloe, Darren, Evelyn, Farid and Grace; active Owner-to-Delegate sharing, revoked-share history and independent notifications |
| Parcel Collection | Completed collection records linking the actual Resident collector and verifying Guard; unread and read notifications |

Application-visible names, purposes, tracking numbers and notification messages are written as ordinary community records. Internal fixture labels such as `TEST`, `DEMO` and seed markers are not placed in those displayed fields.

**Hosted sample accounts:** The current hosted `cvpms-backend` project has nine dedicated `@cvpms.test` sign-in accounts (one Admin, one Guard and seven Residents). All nine profiles are active, all nine email addresses are confirmed, and each stored password hash was verified against the password above on 2026-11-22. This applies only to these dedicated sample identities. Never assume other users share this password. Never put the service-role key in the Android app.

**线上样本账号：**当前托管的 `cvpms-backend` 有 9 个专用 `@cvpms.test` 登录账号（1 个 Admin、1 个 Guard、7 个 Resident）。截至 2026-11-22，9 个账号均为 active、Email 已验证，且逐一确认密码哈希与上方密码匹配。此结果只适用于这些专用样本账号，不能推断其他用户也使用相同密码。绝不能把 service-role key 放进 Android App。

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


### Current hosted sample coverage / 当前托管样本覆盖

The hosted Maple Residences dataset currently contains 24 Units (23 active and one inactive), 11 active Resident-Unit memberships, 10 visitor pre-approvals, 7 gate records, 17 parcels, 13 private inbox notifications and 5 completed collection records. It also includes 2 active parcel shares, 1 revoked share and 3 active personal collection credentials. The operational fields show ordinary names, visit purposes, courier names and tracking references; internal seed labels are kept out of application-visible fields.


### Suggested role-by-role walkthrough / 角色测试顺序

| Sign in as | What to verify |
|---|---|
| Admin — `admin@cvpms.test` | Review the 24-Unit directory, all accounts, the inactive Block C / F4-U2 Unit, and its disabled access key. |
| Guard — `guard@cvpms.test` | Review the 3 visitors currently checked in and 4 completed visits; register a new walk-in, validate a newly generated Resident QR pass, and check a visitor out. Review all 17 parcels, assign an unallocated parcel and verify a collection OTP. |
| Alicia — `alicia.tan@cvpms.test` | Review Block A / F1-U1 visitor requests, create a new visitor pass, view her own parcels and manage her existing Owner-to-Brandon shares. |
| Brandon — `brandon.lim@cvpms.test` | Confirm that only the two parcels explicitly shared by Alicia are visible; generate a personal collection OTP as Delegate. |
| Darren — `darren.wong@cvpms.test` | Confirm Block A / F1-U2 data is separate from F1-U1 and review his two current parcels plus collection history. |
| Evelyn — `evelyn.goh@cvpms.test` and Farid — `farid.aziz@cvpms.test` | Confirm Evelyn's private parcels remain visible to her and Farid cannot see the parcel share she revoked. |
| Grace — `grace.chan@cvpms.test` | Confirm Block B / F1-U2 shows her own parcel and notification, not another household member's parcel. |
| Chloe — `chloe.ng@cvpms.test` | Review multiple completed collection records and her own parcel history. |

For an end-to-end new parcel test, use Guard to receive a new parcel for an occupied Unit, assign it to a Resident, then sign in as that Resident to view the private notification and generate a personal OTP. Sign in as Guard again to verify the OTP. Repeat with a different household to confirm that sharing is never inherited from Unit membership.
