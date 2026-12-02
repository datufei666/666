# 辰光Agent平台 产品需求文档 V2

## RBAC 权限控制补齐

| 项目 | 内容 |
|---|---|
| 文档版本 | V2.0 |
| 文档状态 | 已评审（Approved） |
| 编写日期 | 2026-12-02 |
| 适用阶段 | 需求对齐（本阶段不包含任何代码实现） |
| 关联文档 | `docs/PROJECT_SPEC.md`、`app/docs/09-系统管理.md`、`app/docs/10-API接口规范.md` |
| 变更主题 | 补齐 RBAC 权限控制：从“可存储的权限数据”升级为“可执行的功能级权限体系” |

> **文档权威性说明**：`docs/PROJECT_SPEC.md` 对现状的描述已过期（仍将业务模块列为待实现、数据库写为 MySQL），与本文冲突时以本文为准；该文档建议在本版评审后单独更新。

---

## 1. 修订记录

| 版本 | 日期 | 修订内容 | 状态 |
|---|---|---|---|
| V1 | 2026-03-20 | 初版项目说明书，描述已有 RBAC 数据结构与 CRUD 能力 | 已发布 |
| V2.0 | 2026-12-02 | 基于现状审计，补齐权限执行、权限码规范、内置角色、账号生命周期、前端权限控制与验收标准 | 待评审 |

### 1.1 V2 与 V1 的差异摘要

1. 明确 V1 中“已有 RBAC 数据结构”不等于“已完成 RBAC”：权限从未参与接口鉴权。
2. 新增功能级权限码规范、全量权限矩阵与接口鉴权矩阵。
3. 明确超级管理员语义、内置角色保护规则与账号生命周期。
4. 明确权限变更**立即生效**的技术与产品语义。
5. 明确前端菜单、路由、按钮三层权限控制及 403 处理。
6. 补充数据模型变更、接口变更、迁移方案、验收标准与测试建议。
7. 明确后续版本的数据归属隔离（方案 B）与多租户隔离（方案 C）不在本版范围。

---

## 2. 背景与现状审计

### 2.1 问题陈述

平台当前已经具备用户、角色、权限三张核心表及两张关联表，也实现了角色/权限的 CRUD 与分配接口。但实际运行时：

- 除 `/api/v1/users/me` 与知识库上传接口外，**所有业务接口都没有校验登录态**；
- **没有任何接口校验权限码**，角色和权限数据只“存得下、查得出”，不参与鉴权；
- 新建用户没有角色，却因为后端不校验而能操作全部功能；
- 前端只判断“本地是否存在 token”，菜单全量展示，不区分角色；
- 登录 token 不携带权限，`/users/me` 也不返回角色和权限。

因此，项目当前处于 **“有 RBAC 数据模型，无 RBAC 执行”** 的状态。

### 2.2 现状盘点

| 能力 | 现状 | 结论 |
|---|---|---|
| 用户/角色/权限数据模型 | `users`、`roles`、`permissions`、`user_roles`、`role_permissions` 已建 | ✅ 可复用 |
| 角色/权限 CRUD | 已实现 | ✅ 可复用 |
| 用户分配角色 | `PUT /users/{id}/roles` 已实现 | ⚠️ 接口可用，但未做保护 |
| 角色分配权限 | `PUT /roles/{id}/permissions` 已实现 | ⚠️ 接口可用，但未做保护 |
| 接口登录态校验 | 仅 `/users/me`、知识库上传使用 `get_current_user` | ❌ 大面积缺失 |
| 接口权限码校验 | 无 | ❌ 完全缺失 |
| 超级管理员语义 | 有 `is_superuser` 字段，但从未使用 | ❌ 未落地 |
| 权限码规范 | `user:list` 与 `agent:*` 两种风格混用 | ❌ 无统一规范 |
| 新建用户角色 | `UserCreate` 不含角色，创建后为零角色用户 | ❌ 不闭环 |
| 用户启用/禁用 | 有 `is_active` 字段，无管理接口 | ❌ 缺失 |
| 重置密码 / 修改密码 | 无接口 | ❌ 缺失 |
| 登录态权限信息 | JWT 仅含 `sub/username/email`；`/users/me` 不返回角色权限 | ❌ 缺失 |
| 前端菜单权限 | 全量展示 | ❌ 缺失 |
| 前端路由权限 | 仅判断 token 是否存在 | ❌ 缺失 |
| 前端按钮权限 | 无 | ❌ 缺失 |
| 内置角色保护 | 无 `is_system` 标记，内置角色可被删除 | ❌ 有锁死风险 |
| 日志安全 | 登录服务以 INFO 记录完整 JWT，鉴权依赖会打印 token | ❌ 需移除 |

### 2.3 问题影响

| 影响 | 说明 | 严重度 |
|---|---|---|
| 未授权访问 | 未登录用户可直接调用用户、角色、权限、Agent、模型、Prompt、知识库、工具接口 | 高 |
| 越权操作 | 任何已登录用户都能删除用户、修改角色、分配权限、删除业务资源 | 高 |
| 权限形同虚设 | 管理员在界面上分配的角色和权限不会产生任何实际效果 | 高 |
| 新建用户不可控 | 新用户零角色，但可操作全部功能，无法按岗位收敛权限 | 高 |
| 无法撤权 | 即使未来补上鉴权，若把权限写入 JWT，撤权也存在 30 分钟窗口 | 中 |
| 管理闭环缺失 | 无法禁用离职用户、无法重置密码，账号安全无法保障 | 中 |
| 误删内置角色 | `admin` 角色可被删除，可能导致系统无人可管理 | 中 |

### 2.4 本版定位

本版（V2）只做**功能级权限（方案 A）**：

- 控制“能不能进入某个模块、能不能执行某个动作”；
- 不控制“能看到哪些数据行”；
- 不引入部门、租户、字段级权限。

---

## 3. 目标与非目标

### 3.1 目标

| 编号 | 目标 | 可衡量结果 |
|---|---|---|
| G1 | 所有受保护接口先认证后授权 | 未登录访问任意受保护接口返回 `code=401`；无权限返回 `code=403` |
| G2 | 建立统一权限码规范 | 全量权限码遵循 `模块:动作`，旧权限码完成迁移 |
| G3 | 权限变更立即生效 | 管理员修改角色权限后，目标用户下一次请求即按新权限判定 |
| G4 | 新建用户权限闭环 | 创建用户必须分配至少一个角色，零角色用户不可存在 |
| G5 | 前端按权限呈现 | 菜单、路由、操作按钮均按有效权限过滤；直接访问无权限路由进入 403 |
| G6 | 账号生命周期闭环 | 支持启用/禁用、管理员重置密码、用户修改本人密码 |
| G7 | 防止管理锁死 | 内置角色、最后一个超级管理员、当前登录人均有保护规则 |

### 3.2 非目标

| 编号 | 非目标 | 说明 |
|---|---|---|
| NG1 | 数据行级隔离 | 非管理员查看/修改“自己创建的数据”不在本版范围（方案 B，后续版本） |
| NG2 | 组织/租户隔离 | 部门、租户、多客户隔离不在本版范围（方案 C，后续版本） |
| NG3 | 字段级权限 | 同一资源内不同字段的可见性不在本版范围 |
| NG4 | 权限变更审批流 | 双人复核、审批后生效不在本版范围 |
| NG5 | 审计日志后端 | 本版只写应用日志，不落地 `/system/audit` 的审计数据 |
| NG6 | API Key 鉴权 | `/system/api-keys` 相关能力不在本版范围 |
| NG7 | SSO / LDAP / OAuth 登录 | 仍使用账号密码 + 图形验证码 |
| NG8 | 前端单元测试框架引入 | 本版前端以手工验收清单为准 |

### 3.3 反目标

以下做法即使“看起来能用”，也视为本版失败：

1. **只在前端隐藏菜单，后端不校验**——视为未实现 RBAC。
2. **把权限列表写入 JWT**——撤权延迟，违背“立即生效”目标。
3. **按用户名或角色 code 硬编码判断**（如 `if username == "admin"`）——视为未实现 RBAC。
4. **允许零角色用户存在**——违背 G4。
5. **允许删除内置管理员角色或最后一个超级管理员**——违背 G7。
6. **用 HTTP 200 + `code=200` 掩盖鉴权失败**——鉴权失败必须返回明确的 401/403 业务码。

---

## 4. 用户与使用场景

### 4.1 用户角色

| 角色 | 说明 | 典型职责 |
|---|---|---|
| 超级管理员 | `is_superuser=true` 的账号，系统初始化时创建 | 系统兜底管理、权限体系维护 |
| 管理员 | 持有内置 `admin` 角色（含 `*` 权限） | 用户、角色、权限、业务全量管理 |
| 运营人员 | 持有内置 `operator` 角色 | 日常创建和维护 Agent、Prompt、知识库、工具；只读系统配置 |
| 只读用户 | 持有内置 `viewer` 角色 | 查看业务模块与统计数据，不可创建、修改、删除 |
| 自定义角色用户 | 由管理员按需组合权限 | 按岗位精确授权 |

### 4.2 关键场景

| 编号 | 场景 | 期望结果 |
|---|---|---|
| S1 | 新员工入职，管理员创建账号并分配 `viewer` 角色 | 新员工登录后只能看到有查看权限的菜单 |
| S2 | 运营人员尝试删除 Agent | 后端返回 403，前端提示无权限，删除按钮不可见 |
| S3 | 管理员把某角色的 `knowledge:update` 移除 | 该角色下所有用户下一次请求立即无法编辑知识库 |
| S4 | 管理员禁用离职用户 | 该用户当前 token 下一次请求即失效，返回 401 |
| S5 | 用户忘记密码，管理员重置 | 用户旧 token 立即失效，使用新密码重新登录 |
| S6 | 用户直接输入无权限的 URL | 前端进入 403 页面，不渲染目标页面内容 |
| S7 | 管理员误操作要删除 `admin` 角色 | 系统拒绝，提示内置角色不可删除 |
| S8 | 管理员要禁用自己 | 系统拒绝，提示不能禁用当前登录账号 |

---

## 5. 术语

| 术语 | 定义 |
|---|---|
| RBAC | 基于角色的访问控制（Role-Based Access Control） |
| 权限码 | 形如 `模块:动作` 的字符串，是鉴权的最小单位 |
| 有效权限 | 用户所有角色权限的并集；超级管理员视为拥有全部权限 |
| 内置角色 | 系统种子数据创建的角色，`is_system=true`，不可删除 |
| 系统权限 | 由代码/种子数据定义、与接口绑定的权限，`is_system=true` |
| 功能级权限 | 只判断“能否执行某动作”，不判断“能操作哪条数据” |
| 立即生效 | 权限数据变更后，不需要重新登录，下一次请求即按新权限判定 |
| 通配权限 | `*` 表示全部权限，仅内置 `admin` 角色与超级管理员拥有；本版不提供模块级通配 |

---

## 6. 总体方案

### 6.1 方案选择

| 方案 | 内容 | 取舍 | 结论 |
|---|---|---|---|
| A. 功能级权限 | 接口绑定权限码；前端按权限控制菜单/路由/按钮；数据全员可见 | 改动集中、与现有模型贴合、可快速闭环 | **本版采用** |
| B. 功能级 + 数据归属 | 在 A 之上，非管理员只能操作自己创建的数据 | 需要给各业务表补归属过滤与管理员例外，改动面大 | 后续版本 |
| C. 功能级 + 组织/租户隔离 | 引入部门/租户维度 | 模型、接口、种子数据全面扩展 | 后续版本 |

### 6.2 权限模型

```
用户 User ──M:N──> 角色 Role ──M:N──> 权限 Permission
   │                  │                   │
   └ is_superuser ────┴── is_system ──────┴── is_system
```

判定规则（按优先级）：

1. 用户未登录 / token 无效 / 账号禁用 → `401`。
2. 用户 `is_superuser=true` → 放行（视为拥有 `*`）。
3. 用户有效权限包含 `*` → 放行。
4. 用户有效权限包含目标权限码 → 放行。
5. 否则 → `403`。

### 6.3 权限判定流程

```
请求进入
  │
  ├─ 公开接口？──是──> 直接处理
  │       否
  ├─ 解析 Bearer Token ──失败──> 401
  │
  ├─ 查询用户 ──不存在/禁用/token_version 不匹配──> 401
  │
  ├─ 接口在白名单（公开/仅登录）？──是──> 放行
  │       否
  ├─ 接口是否声明权限码？──否──> 视为配置错误（默认拒绝，记录 ERROR）
  │       是
  ├─ 超级管理员？──是──> 放行
  │
  ├─ 计算有效权限（角色并集）
  ├─ 命中 * 或精确码？──是──> 放行
  │       否
  └─ 403（记录 WARNING 日志）
```

### 6.4 生效机制：立即生效

本版明确采用**立即生效**：

- 权限**不写入 JWT**，JWT 只保存用户标识与 token 版本。
- 每次受保护请求都根据数据库中的用户-角色-权限关系计算有效权限。
- 不引入跨请求的权限缓存（如 Redis 60 秒缓存），避免撤权延迟。
- 同一请求内可复用已计算的权限集合，避免重复查询。
- 角色/权限变更、用户角色变更后，目标用户下一次请求即按新权限判定。
- 前端权限信息可能短暂过期；后端始终是唯一权威，前端在收到 403 时刷新自身权限。

**性能约束**：单次鉴权新增数据库查询不超过 3 条；可通过一次联表查询或 `selectin` 预加载实现，目标为接口 p95 延迟增加不超过 20ms。

---

## 7. 功能需求

### 7.1 权限码规范

#### 7.1.1 格式

- 统一格式：`<模块>:<动作>`。
- 模块使用小写英文，单词间用下划线，例如 `api_key`。
- 动作使用固定枚举，见下表。
- 权限码全局唯一、创建后不可修改。
- 后端代码、种子数据、前端路由配置三处必须使用同一份权限码清单。

#### 7.1.2 动作枚举

| 动作 | 含义 | 典型接口 |
|---|---|---|
| `view` | 查看列表、详情、版本、配置 | GET |
| `create` | 新建资源 | POST |
| `update` | 修改资源、启用/禁用、重试、编辑分段 | PUT / POST |
| `delete` | 删除资源 | DELETE |
| `publish` | 发布、回滚版本 | POST |
| `execute` | 试运行、测试、检索测试、连接测试 | POST |
| `manage` | 高风险管理动作：启动/停止 Agent、分配角色、分配权限、重置密码 | PUT / POST |

#### 7.1.3 通配规则

| 权限码 | 含义 | 使用范围 |
|---|---|---|
| `*` | 全部权限 | 仅内置 `admin` 角色持有；超级管理员隐式拥有 |
| `<模块>:<动作>` | 精确动作 | 常规权限，所有非 admin 角色均按精确码授权 |

**本版不提供模块级通配 `模块:*`。** 旧权限码中的 `agent:*`、`model:*` 等在迁移时一律拆分为精确权限码；自定义角色需要某模块全部动作时，在权限矩阵中逐项勾选。这样可保证权限表、角色分配界面与后端判定三处语义一致。

#### 7.1.4 旧权限码迁移映射

| 旧权限码 | 新权限码 | 处理方式 |
|---|---|---|
| `user:list` | `user:view` | 重命名 |
| `user:create` | `user:create` | 保留 |
| `user:update` | `user:update` | 保留 |
| `user:delete` | `user:delete` | 保留 |
| `role:list` | `role:view` | 重命名 |
| `role:assign` | `role:manage` | 重命名并扩展含义 |
| `permission:list` | `permission:view` | 重命名 |
| `agent:*` | 拆分为 `agent:view/create/update/delete/publish/manage` | 拆分并补齐 |
| `model:*` | 拆分为 `model:view/create/update/delete` | 拆分并补齐 |
| `prompt:*` | 拆分为 `prompt:view/create/update/delete/publish` | 拆分并补齐 |
| `knowledge:*` | 拆分为 `knowledge:view/create/update/delete/execute` | 拆分并补齐 |
| `tool:*` | 拆分为 `tool:view/create/update/delete/execute` | 拆分并补齐 |

> 旧通配码只拆分到该模块在旧版本中已存在的动作；本版新增的 `agent:execute`、`model:execute` 不自动继承，需管理员显式分配。

### 7.2 权限全量清单

> 标记“预留”的权限码本期用于前端菜单/路由控制；对应后端模块尚未实现，待后端接口落地后必须补上服务端校验。

#### 7.2.1 平台与业务模块

| 模块 | 权限码 | 说明 |
|---|---|---|
| 全局 | `*` | 全部权限（系统权限） |
| 工作台 | `dashboard:view` | 查看工作台 |
| Agent | `agent:view` | 查看 Agent、版本、监控 |
| Agent | `agent:create` | 创建 Agent |
| Agent | `agent:update` | 编辑 Agent |
| Agent | `agent:delete` | 删除 Agent |
| Agent | `agent:publish` | 发布、回滚版本 |
| Agent | `agent:manage` | 启动、停止 Agent |
| Agent | `agent:execute` | 对话测试（预留，后端暂无测试接口） |
| 模型 | `model:view` | 查看模型 |
| 模型 | `model:create` | 添加模型 |
| 模型 | `model:update` | 编辑模型 |
| 模型 | `model:delete` | 删除模型 |
| 模型 | `model:execute` | 测试模型（预留，后端暂无模型测试接口；用于 `/models/:id/test` 路由） |
| 供应商 | `provider:view` | 查看供应商 |
| 供应商 | `provider:create` | 创建供应商 |
| 供应商 | `provider:update` | 编辑供应商 |
| 供应商 | `provider:delete` | 删除供应商 |
| 供应商 | `provider:execute` | 测试连接 |
| Prompt | `prompt:view` | 查看 Prompt、版本 |
| Prompt | `prompt:create` | 创建 Prompt |
| Prompt | `prompt:update` | 编辑 Prompt |
| Prompt | `prompt:delete` | 删除 Prompt |
| Prompt | `prompt:publish` | 发布、回滚版本 |
| 知识库 | `knowledge:view` | 查看知识库、文档、分段 |
| 知识库 | `knowledge:create` | 创建知识库、上传文档 |
| 知识库 | `knowledge:update` | 编辑知识库/配置、重试文档、编辑分段 |
| 知识库 | `knowledge:delete` | 删除知识库、文档、分段 |
| 知识库 | `knowledge:execute` | 检索测试 |
| 工具 | `tool:view` | 查看工具 |
| 工具 | `tool:create` | 注册工具 |
| 工具 | `tool:update` | 编辑工具、启用/禁用 |
| 工具 | `tool:delete` | 删除工具 |
| 工具 | `tool:execute` | 测试工具 |
| 对话日志 | `conversation:view` | 查看对话列表/详情（预留） |
| 对话日志 | `conversation:update` | 标注对话（预留） |
| 数据统计 | `analytics:view` | 查看用量/费用/评估（预留） |

#### 7.2.2 系统管理模块

| 模块 | 权限码 | 说明 |
|---|---|---|
| 用户 | `user:view` | 查看用户列表/详情/用户角色 |
| 用户 | `user:create` | 创建用户 |
| 用户 | `user:update` | 编辑用户、启用/禁用 |
| 用户 | `user:delete` | 删除用户 |
| 用户 | `user:manage` | 分配角色、重置密码 |
| 角色 | `role:view` | 查看角色列表/详情 |
| 角色 | `role:create` | 创建角色 |
| 角色 | `role:update` | 编辑角色名称/描述 |
| 角色 | `role:delete` | 删除角色 |
| 角色 | `role:manage` | 给角色分配权限 |
| 权限 | `permission:view` | 查看权限列表/详情 |
| 权限 | `permission:create` | 创建自定义权限 |
| 权限 | `permission:update` | 编辑权限名称/描述 |
| 权限 | `permission:delete` | 删除自定义权限 |
| API Key | `api_key:view/create/update/delete` | 预留 |
| 审计日志 | `audit:view` | 预留 |
| 告警规则 | `alert:view`、`alert:manage` | 预留 |
| 系统配置 | `settings:view`、`settings:update` | 预留 |

### 7.3 内置角色

| 角色 code | 名称 | `is_system` | 权限范围 | 保护规则 |
|---|---|---|---|---|
| `admin` | 管理员 | 是 | `*` | 不可删除；code 不可改；权限固定为 `*`，不可重新分配 |
| `operator` | 运营人员 | 是 | 见下表 | 不可删除；code 不可改；权限可由管理员调整 |
| `viewer` | 只读用户 | 是 | 见下表 | 不可删除；code 不可改；权限可由管理员调整 |

#### 7.3.1 `operator` 默认权限

- 工作台：`dashboard:view`
- Agent：`agent:view`、`agent:create`、`agent:update`、`agent:publish`、`agent:manage`、`agent:execute`
- 模型：`model:view`
- 供应商：`provider:view`
- Prompt：`prompt:view`、`prompt:create`、`prompt:update`、`prompt:publish`
- 知识库：`knowledge:view`、`knowledge:create`、`knowledge:update`、`knowledge:execute`
- 工具：`tool:view`、`tool:create`、`tool:update`、`tool:execute`
- 对话日志：`conversation:view`、`conversation:update`
- 数据统计：`analytics:view`
- 系统管理（只读）：`user:view`、`role:view`、`permission:view`

**不含任何 `delete` 权限，不含系统写权限。**

#### 7.3.2 `viewer` 默认权限

- 工作台：`dashboard:view`
- Agent：`agent:view`
- 模型：`model:view`
- 供应商：`provider:view`
- Prompt：`prompt:view`
- 知识库：`knowledge:view`
- 工具：`tool:view`
- 对话日志：`conversation:view`
- 数据统计：`analytics:view`

**不含任何写权限、执行权限和系统管理权限。**

#### 7.3.3 超级管理员

- `is_superuser=true` 的用户绕过所有权限码校验。
- 超级管理员身份不通过业务接口授予或撤销，仅由种子数据或运维手段设置。
- `/users/me` 对超级管理员返回 `permissions: ["*"]`。
- 系统必须始终保留至少一个启用的超级管理员，详见 7.11。

### 7.4 用户管理需求

#### 7.4.1 创建用户

- 字段：用户名、邮箱、初始密码、角色（多选，至少一个）、是否启用（默认启用）。
- 用户名、邮箱唯一性校验沿用现有逻辑。
- 角色列表必须全部存在；否则返回 400。
- 未选择任何角色返回 400，**不允许创建零角色用户**。
- 密码规则：长度 6–64 位，使用现有 bcrypt 加密。
- 创建成功后，用户列表返回其角色信息。

#### 7.4.2 编辑用户

- 允许修改：邮箱、启用状态。
- 不允许通过编辑接口修改：用户名、密码、超级管理员标记、角色（角色走独立接口）。
- 邮箱仍需唯一性校验。
- 禁用用户时递增 `token_version`，并配合 `is_active` 校验；该用户下一次请求返回 401。
- 重新启用用户不恢复旧 token；用户必须重新登录。

#### 7.4.3 分配角色

- 复用 `PUT /api/v1/users/{id}/roles`。
- 请求体为角色 ID 列表，整体替换。
- 角色列表必须全部存在，且**至少保留一个角色**；否则返回 400。
- 分配完成后立即生效，无需用户重新登录。
- 操作需要 `user:manage` 权限。
- 除超级管理员外，操作者不能修改自己的角色（包括给自己新增或移除角色），防止自我提权。

#### 7.4.4 重置密码（管理员）

- 接口：`POST /api/v1/users/{id}/reset-password`。
- 请求体：新密码（6–64 位）。
- 操作需要 `user:manage` 权限。
- 重置成功后递增目标用户的 `token_version`，使其所有已签发 token 立即失效。
- 不允许通过该接口重置当前登录用户自己的密码，应使用“修改本人密码”。
- 前端在操作成功后提示“密码已重置，请通知用户重新登录”。

#### 7.4.5 修改本人密码

- 接口：`PUT /api/v1/users/me/password`。
- 请求体：旧密码、新密码。
- 旧密码错误返回 400。
- 新密码与旧密码相同返回 400。
- 成功后递增本人 `token_version`，前端清除 token 并跳转登录页，要求重新登录。
- 该接口只要求登录态，不要求额外权限码。

#### 7.4.6 删除用户

- 复用 `DELETE /api/v1/users/{id}`，需要 `user:delete` 权限。
- 不允许删除当前登录用户。
- 不允许删除最后一个启用的超级管理员。
- 删除后该用户所有 token 立即失效。

#### 7.4.7 用户列表与筛选

- 列表返回：ID、用户名、邮箱、启用状态、角色列表、是否超级管理员、最后登录时间。
- 支持按关键词（用户名/邮箱）、角色、启用状态筛选。
- 分页查询统一使用 `GET /api/v1/users/search`，沿用 `PageParams` / `PageResult`。
- `GET /api/v1/users` 保留为非分页接口，仅用于下拉选择等场景，不作为用户管理页的数据源。

### 7.5 角色管理需求

#### 7.5.1 创建角色

- 字段：角色 code、名称、描述。
- code 唯一，创建后不可修改。
- 新建角色 `is_system=false`。
- 需要 `role:create` 权限。

#### 7.5.2 编辑角色

- 允许修改名称、描述。
- 不允许修改 code、`is_system`。
- 需要 `role:update` 权限。

#### 7.5.3 分配权限

- 复用 `PUT /api/v1/roles/{id}/permissions`。
- 请求体为权限 ID 列表，整体替换。
- 内置 `admin` 角色不允许重新分配权限（固定 `*`）。
- `operator`、`viewer` 与自定义角色允许调整。
- `*` 权限只允许内置 `admin` 角色持有；分配接口必须拒绝将 `*` 分配给其他角色。
- 操作需要 `role:manage` 权限。
- 除超级管理员外，操作者不能修改自己当前所属角色的权限，防止通过修改自身角色实现提权。
- 分配完成后，该角色下所有用户下一次请求立即按新权限判定。

#### 7.5.4 删除角色

- 需要 `role:delete` 权限。
- 内置角色（`is_system=true`）不允许删除。
- 仍有用户绑定的角色不允许删除，需先解除绑定。
- 删除后关联的 `user_roles`、`role_permissions` 记录级联清理。

#### 7.5.5 角色列表

- 返回：ID、code、名称、描述、权限列表、用户数量、是否内置。
- 分页查询统一使用 `GET /api/v1/roles/search`，沿用 `PageParams` / `PageResult`。
- `GET /api/v1/roles/` 保留为非分页接口，仅用于下拉选择等场景，不作为角色管理页的数据源。

### 7.6 权限管理需求

#### 7.6.1 权限来源

- 系统权限由代码/种子数据定义，`is_system=true`。
- 系统权限不可删除、不可修改 code；名称和描述可编辑。
- 自定义权限允许创建、编辑、删除，`is_system=false`。
- 自定义权限必须遵循 `<模块>:<动作>` 格式，动作必须在 7.1.2 枚举内；`*` 不允许通过创建接口生成。
- 自定义权限若未绑定后端接口，前端需标注“未绑定接口，仅作预留”。

#### 7.6.2 权限列表

- 返回：ID、code、名称、描述、是否系统权限；所属模块由前端按 code 前缀推导，不作为后端响应字段。
- 支持按模块分组展示、关键词搜索与分页。
- 权限管理页面必须按模块分组，并提供动作说明，避免管理员误配。

#### 7.6.3 权限删除保护

- 系统权限不可删除。
- 已被角色引用的自定义权限不可删除，需先解除引用。

### 7.7 登录与当前用户

#### 7.7.1 登录

- 登录接口保持不变：验证码 → 用户名密码 → 签发 JWT。
- JWT 载荷保留 `sub`、`username`、`email`，新增 `ver`（token 版本）。
- **不把角色列表或权限列表写入 JWT。**
- 迁移前签发的、不含 `ver` 的旧 token 按 `ver=0` 处理；用户 `token_version=0` 时可继续使用，密码修改/重置后自然失效。
- 登录成功后，前端必须调用 `GET /api/v1/users/me` 获取角色与有效权限。

#### 7.7.2 当前用户接口

`GET /api/v1/users/me` 返回：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | int | 用户 ID |
| `username` | string | 用户名 |
| `email` | string | 邮箱 |
| `is_active` | bool | 是否启用 |
| `is_superuser` | bool | 是否超级管理员 |
| `roles` | RoleBrief[] | 角色列表（id、code、name） |
| `permissions` | string[] | 有效权限码列表，去重排序；超级管理员返回 `["*"]` |
| `last_login` | string \| null | 最后登录时间 |

- 该接口只要求登录态，不要求权限码。
- 前端以此接口作为权限唯一来源。

### 7.8 接口鉴权矩阵

#### 7.8.1 公开接口（无需登录）

> **鉴权失败统一契约**：所有受保护接口（本表以外的全部接口）在缺少 `Authorization` 头、Bearer 格式错误、token 无效/过期时，都必须返回 HTTP 200 + `{code:401, message, data:null}`，不得返回 FastAPI 默认的 HTTP 401 + `{"detail": ...}`。鉴权依赖必须把“缺头/格式错误”转换为统一的业务异常。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/health` | 健康检查 |
| GET | `/api/v1/captcha` | 获取验证码 |
| POST | `/api/v1/captcha` | 校验验证码 |
| POST | `/api/v1/auth/login` | 登录 |

#### 7.8.2 仅需登录（无需权限码）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/v1/users/me` | 当前用户信息与权限 |
| PUT | `/api/v1/users/me/password` | 修改本人密码 |

#### 7.8.3 用户模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/users` | `user:create` |
| GET | `/api/v1/users` | `user:view` |
| GET | `/api/v1/users/search` | `user:view` |
| GET | `/api/v1/users/{id}` | `user:view` |
| GET | `/api/v1/users/{id}/roles` | `user:view` |
| PUT | `/api/v1/users/{id}` | `user:update` |
| DELETE | `/api/v1/users/{id}` | `user:delete` |
| PUT | `/api/v1/users/{id}/roles` | `user:manage` |
| POST | `/api/v1/users/{id}/reset-password` | `user:manage` |

#### 7.8.4 角色模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/roles` | `role:create` |
| GET | `/api/v1/roles/` | `role:view` |
| GET | `/api/v1/roles/search` | `role:view` |
| GET | `/api/v1/roles/{id}` | `role:view` |
| PUT | `/api/v1/roles/{id}` | `role:update` |
| DELETE | `/api/v1/roles/{id}` | `role:delete` |
| PUT | `/api/v1/roles/{id}/permissions` | `role:manage` |

#### 7.8.5 权限模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/permissions` | `permission:create` |
| GET | `/api/v1/permissions/` | `permission:view` |
| GET | `/api/v1/permissions/search` | `permission:view` |
| GET | `/api/v1/permissions/{id}` | `permission:view` |
| PUT | `/api/v1/permissions/{id}` | `permission:update` |
| DELETE | `/api/v1/permissions/{id}` | `permission:delete` |

#### 7.8.6 Agent 模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/agents` | `agent:create` |
| GET | `/api/v1/agents` | `agent:view` |
| GET | `/api/v1/agents/{id}` | `agent:view` |
| GET | `/api/v1/agents/{id}/versions` | `agent:view` |
| PUT | `/api/v1/agents/{id}` | `agent:update` |
| DELETE | `/api/v1/agents/{id}` | `agent:delete` |
| POST | `/api/v1/agents/{id}/start` | `agent:manage` |
| POST | `/api/v1/agents/{id}/stop` | `agent:manage` |
| POST | `/api/v1/agents/{id}/publish` | `agent:publish` |
| POST | `/api/v1/agents/{id}/rollback` | `agent:publish` |
| POST | `/api/v1/agents/{id}/test`（未来） | `agent:execute` |

#### 7.8.7 模型与供应商模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/models` | `model:create` |
| GET | `/api/v1/models` | `model:view` |
| GET | `/api/v1/models/{id}` | `model:view` |
| PUT | `/api/v1/models/{id}` | `model:update` |
| DELETE | `/api/v1/models/{id}` | `model:delete` |
| POST | `/api/v1/models/{id}/test`（未来） | `model:execute` |
| POST | `/api/v1/providers` | `provider:create` |
| GET | `/api/v1/providers` | `provider:view` |
| GET | `/api/v1/providers/{id}` | `provider:view` |
| PUT | `/api/v1/providers/{id}` | `provider:update` |
| DELETE | `/api/v1/providers/{id}` | `provider:delete` |
| POST | `/api/v1/providers/{id}/test` | `provider:execute` |

#### 7.8.8 Prompt 模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/prompts` | `prompt:create` |
| GET | `/api/v1/prompts` | `prompt:view` |
| GET | `/api/v1/prompts/{id}` | `prompt:view` |
| GET | `/api/v1/prompts/{id}/versions` | `prompt:view` |
| PUT | `/api/v1/prompts/{id}` | `prompt:update` |
| DELETE | `/api/v1/prompts/{id}` | `prompt:delete` |
| POST | `/api/v1/prompts/{id}/publish` | `prompt:publish` |
| POST | `/api/v1/prompts/{id}/rollback` | `prompt:publish` |

#### 7.8.9 知识库模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/knowledge-bases` | `knowledge:create` |
| GET | `/api/v1/knowledge-bases` | `knowledge:view` |
| GET | `/api/v1/knowledge-bases/{id}` | `knowledge:view` |
| PUT | `/api/v1/knowledge-bases/{id}` | `knowledge:update` |
| PUT | `/api/v1/knowledge-bases/{id}/config` | `knowledge:update` |
| DELETE | `/api/v1/knowledge-bases/{id}` | `knowledge:delete` |
| POST | `/api/v1/knowledge-bases/{id}/documents` | `knowledge:create` |
| GET | `/api/v1/knowledge-bases/{id}/documents` | `knowledge:view` |
| DELETE | `/api/v1/knowledge-bases/{id}/documents/{doc_id}` | `knowledge:delete` |
| POST | `/api/v1/knowledge-bases/{id}/documents/{doc_id}/retry` | `knowledge:update` |
| GET | `/api/v1/knowledge-bases/{id}/documents/{doc_id}/segments` | `knowledge:view` |
| GET | `/api/v1/knowledge-bases/{id}/segments` | `knowledge:view` |
| PUT | `/api/v1/knowledge-bases/{id}/segments/{seg_id}` | `knowledge:update` |
| DELETE | `/api/v1/knowledge-bases/{id}/segments/{seg_id}` | `knowledge:delete` |
| POST | `/api/v1/knowledge-bases/{id}/retrieval-test` | `knowledge:execute` |

#### 7.8.10 工具模块

| 方法 | 路径 | 权限码 |
|---|---|---|
| POST | `/api/v1/tools` | `tool:create` |
| GET | `/api/v1/tools` | `tool:view` |
| GET | `/api/v1/tools/{id}` | `tool:view` |
| PUT | `/api/v1/tools/{id}` | `tool:update` |
| DELETE | `/api/v1/tools/{id}` | `tool:delete` |
| POST | `/api/v1/tools/{id}/enable` | `tool:update` |
| POST | `/api/v1/tools/{id}/disable` | `tool:update` |
| POST | `/api/v1/tools/{id}/test` | `tool:execute` |

#### 7.8.11 预留模块

以下前端页面已有 UI，但后端接口尚未实现。本期先做前端路由与菜单控制，后端模块落地时必须按同一权限码补齐服务端校验：

| 模块 | 预留权限码 |
|---|---|
| 工作台 | `dashboard:view` |
| 对话日志 | `conversation:view`、`conversation:update` |
| 数据统计 | `analytics:view` |
| API Key | `api_key:view/create/update/delete` |
| 审计日志 | `audit:view` |
| 告警规则 | `alert:view`、`alert:manage` |
| 系统配置 | `settings:view`、`settings:update` |

### 7.9 前端权限控制

#### 7.9.1 权限上下文

- 登录成功后调用 `/users/me`，将用户、角色、有效权限存入全局权限上下文。
- 应用启动时若存在 token，先调用 `/users/me` 恢复上下文；失败则清除 token 并跳转登录。
- 提供统一的 `hasPermission(code)` 判断：`*` → 全部通过；否则精确匹配。
- 上下文加载完成前显示加载态，避免菜单闪烁。

#### 7.9.2 菜单控制

| 菜单 | 所需权限 |
|---|---|
| 工作台 | `dashboard:view` |
| Agent 管理 | `agent:view` |
| 模型管理 | `model:view` |
| Prompt 管理 | `prompt:view` |
| 知识库 | `knowledge:view` |
| 工具管理 | `tool:view` |
| 对话日志 | `conversation:view` |
| 数据统计 | `analytics:view` |
| 系统管理 → 用户管理 | `user:view` |
| 系统管理 → 角色管理 | `role:view` |
| 系统管理 → 权限管理 | `permission:view` |
| 系统管理 → API 密钥 | `api_key:view` |
| 系统管理 → 审计日志 | `audit:view` |
| 系统管理 → 告警规则 | `alert:view` |
| 系统管理 → 系统配置 | `settings:view` |

- 无权限的菜单项不渲染。
- 系统管理分组下所有子项均无权限时，整个分组不渲染。

#### 7.9.3 路由控制

- 路由守卫顺序：登录守卫 → 权限守卫。
- 未登录访问受保护路由 → 跳转 `/login`。
- 已登录但无路由所需权限 → 跳转 `/403`，不渲染目标页面。
- 页面内子路由按动作权限控制：

| 路由 | 所需权限 |
|---|---|
| `/agents/create` | `agent:create` |
| `/agents/:id/edit` | `agent:update` |
| `/agents/:id/test` | `agent:execute` |
| `/agents/:id/versions` | `agent:view` |
| `/agents/:id/monitor` | `agent:view` |
| `/models/create` | `model:create` |
| `/models/:id/edit` | `model:update` |
| `/models/:id/test` | `model:execute` |
| `/models/providers` | `provider:view` |
| `/prompts/create` | `prompt:create` |
| `/prompts/:id/edit` | `prompt:update` |
| `/knowledge/create` | `knowledge:create` |
| `/knowledge/:id/documents` | `knowledge:view` |
| `/knowledge/:id/segments` | `knowledge:view` |
| `/knowledge/:id/test` | `knowledge:execute` |
| `/tools/create` | `tool:create` |
| `/tools/:id` | `tool:view` |

#### 7.9.4 按钮与操作控制

| 操作 | 所需权限 |
|---|---|
| 列表页“新建” | 对应模块 `:create` |
| 编辑/保存 | 对应模块 `:update` |
| 删除 | 对应模块 `:delete` |
| 发布/回滚 | 对应模块 `:publish` |
| 测试/试运行/检索测试/连接测试 | 对应模块 `:execute`（模型测试用 `model:execute`，Agent 对话测试用 `agent:execute`，知识库检索测试用 `knowledge:execute`，工具测试用 `tool:execute`，供应商连接测试用 `provider:execute`） |
| Agent 启动/停止 | `agent:manage` |
| 工具启用/禁用 | `tool:update` |
| 用户启用/禁用 | `user:update` |
| 用户分配角色、重置密码 | `user:manage` |
| 角色分配权限 | `role:manage` |
| 权限新建/编辑/删除 | `permission:create/update/delete` |

- 无权限的操作按钮不渲染，或渲染为禁用态并给出提示；同一页面内保持统一策略，**推荐直接隐藏**。
- 前端隐藏只是体验优化，后端仍必须校验。

#### 7.9.5 403 处理

- 后端返回 `code=403` 时，前端展示“无权限执行此操作”，不跳转登录页、不清除 token。
- 收到 403 后，前端可重新拉取一次 `/users/me` 刷新菜单与按钮状态，最多重试一次。
- 新增 `/403` 路由（仅登录可访问），作为统一的无权限提示页；直接访问无权限路由时跳转该页，并提供“返回工作台”入口。
- 登录后默认落地规则：有 `dashboard:view` → 进入 `/`；否则进入第一个有权限的菜单；均无权限 → 进入 `/403`。
- `/profile`、`/settings` 属于仅登录页面，不计入业务菜单的权限判断。
- 若用户没有任何可访问的业务页面，登录后进入 403 页面，不出现空白页。

#### 7.9.6 401 处理

- 后端返回 HTTP 200 且 `code=401` 时，前端必须与 HTTP 401 同等处理：清除 token、清除权限上下文、跳转 `/login`。该规则覆盖缺少 Authorization 头、Bearer 格式错误、token 过期/无效、账号禁用等情形。
- 当前 `apiClient` 只处理 HTTP 401，本版必须补齐业务码 401 的处理，并保留对 HTTP 401 的兼容分支。

### 7.10 会话与失效

| 场景 | 处理 | 生效时机 |
|---|---|---|
| token 过期 | 返回 401，前端跳转登录 | 30 分钟自然过期 |
| 账号被禁用 | 递增 `token_version`，并校验 `is_active`，返回 401 | 下一次请求 |
| 账号被禁用后重新启用 | 不恢复旧 token；旧 token 的 `ver` 已落后，仍返回 401 | 下一次请求 |
| 密码被管理员重置 | 递增 `token_version`，旧 token 校验失败返回 401 | 下一次请求 |
| 用户修改本人密码 | 递增 `token_version`，前端主动登出 | 立即 |
| 角色权限变更 | 每次请求实时计算，无需 token 变化 | 下一次请求 |
| 用户角色变更 | 每次请求实时计算，无需 token 变化 | 下一次请求 |
| 用户被删除 | 查询不到用户，返回 401 | 下一次请求 |

- JWT 仍使用 HS256、30 分钟有效期，不引入 refresh token。
- 本版不实现 token 黑名单；通过 `token_version` 覆盖密码修改/重置与禁用场景。
- 迁移前签发的旧 token 不含 `ver`，按 `ver=0` 处理；若用户 `token_version>0`，旧 token 立即失效。

### 7.11 保护规则汇总

| 编号 | 规则 | 触发场景 | 期望 |
|---|---|---|---|
| P1 | 不能删除内置角色 | 删除 `admin/operator/viewer` | 400，提示内置角色不可删除 |
| P2 | 不能修改内置角色 code | 编辑内置角色 | code 字段不可编辑 |
| P3 | 不能重新分配 `admin` 角色权限 | 给 `admin` 分配权限 | 400，提示内置管理员角色权限固定 |
| P4 | 不能删除仍有用户绑定的角色 | 删除自定义角色 | 400，提示先解除用户绑定 |
| P5 | 不能禁用/删除当前登录用户 | 用户管理页操作自己 | 400，提示不能操作当前账号 |
| P6 | 不能禁用/删除最后一个启用的超级管理员 | 禁用/删除超级管理员 | 400，提示必须保留至少一个超级管理员 |
| P7 | 不能创建零角色用户 | 创建用户/分配角色 | 400，提示至少选择一个角色 |
| P8 | 不能删除系统权限 | 删除权限 | 400，提示系统权限不可删除 |
| P9 | 不能删除仍被角色引用的自定义权限 | 删除权限 | 400，提示先解除角色引用 |
| P10 | 不能将 `*` 分配给非 `admin` 角色 | 角色分配权限 | 400，提示仅内置管理员角色可持有全部权限 |
| P11 | 管理员不能重置自己的密码 | 用户管理页重置自己 | 400，提示使用“修改本人密码” |
| P12 | 除超级管理员外，不能修改自己的角色 | 给自己分配/移除角色 | 400，提示不能修改当前账号角色 |
| P13 | 除超级管理员外，不能修改自己所属角色的权限 | 编辑自己所属角色的权限 | 400，提示不能修改自身角色权限 |

> **高信任权限说明**：`user:manage`（分配角色、重置密码）与 `role:manage`（分配权限）属于高信任权限。除 P12、P13 阻断自我提权外，本版不限制持有者给其他用户分配角色/权限，也不限制其修改其他角色。管理员应将这两项权限仅授予可信角色；更严格的“不能授予自己未拥有的权限”与双人审批留待后续版本。

---

## 8. 数据模型变更

### 8.1 表结构变更

| 表 | 字段 | 类型 | 默认值 | 说明 |
|---|---|---|---|---|
| `users` | `token_version` | int | 0 | token 版本号；密码变更/重置时递增 |
| `roles` | `is_system` | bool | false | 是否内置角色；内置角色不可删除 |
| `permissions` | `is_system` | bool | false | 是否系统权限；系统权限不可删除 |

### 8.2 不变更的部分

- 继续使用 `user_roles`、`role_permissions` 两张关联表，不新增关联表。
- 继续使用 `is_superuser` 字段表达超级管理员，不新增超级管理员表。
- 继续使用现有 `is_active` 字段表达启用/禁用状态。
- 权限码仍然存放在 `permissions.code`，不新增权限表达式字段。

### 8.3 种子数据要求

1. 三个内置角色：`admin`（管理员）、`operator`（运营人员）、`viewer`（只读用户），均 `is_system=true`。
2. `*` 权限码：名称“全部权限”，`is_system=true`，仅分配给 `admin` 角色。
3. 7.2 节全部系统权限码，均 `is_system=true`。
4. `admin` 角色绑定 `*`；`operator`、`viewer` 按 7.3.1、7.3.2 绑定权限。
5. 初始化管理员账号 `admin / 123456`，`is_superuser=true`，绑定 `admin` 角色。
6. 种子逻辑必须幂等：已有数据库再次执行时，补齐缺失的角色、权限和关联，不重复插入、不清空既有用户数据。
7. 现有 `init_data.py` 的认证种子逻辑在“已存在用户”时提前返回，本版必须调整：认证相关的角色/权限/管理员补齐不能因用户已存在而跳过。
8. 既有 `admin`、`operator` 角色必须回填 `is_system=true`；`admin` 角色的权限集合必须重建为 `{*}`。
9. 既有 `operator` 的权限与 7.3.1 目标差异较大（当前仅有 `user:list`、`role:list`、`permission:list`），种子/迁移必须按 7.3.1 重建；`viewer` 按 7.3.2 创建并授权。
10. 既有自定义角色保持原有业务授权，只做旧权限码映射，不做默认权限覆盖。

### 8.4 数据迁移要求

1. 通过 Alembic 新增三个字段，提供可回滚的 downgrade。
2. 新增非空列必须带数据库默认值：`users.token_version` 使用 `server_default='0'`，`roles.is_system`、`permissions.is_system` 使用 `server_default='false'`。SQLite 与 MySQL 对“非空且无默认值”的加列行为不同，迁移不得依赖数据库隐式补值。
3. **回填内置标记**：已存在的 `admin`、`operator` 角色回填 `is_system=true`；7.2 节全部系统权限码回填 `is_system=true`；`viewer` 角色创建时即为 `is_system=true`；自定义角色与自定义权限保持 `is_system=false`。
4. **重建内置角色权限**：`admin` 角色的权限集合重置为 `{*}`；`operator` 按 7.3.1 重建；`viewer` 按 7.3.2 授权。重建前记录旧权限集合，便于回滚与审计。
5. **迁移旧权限码**：按 7.1.4 完成重命名与拆分；旧的 `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*` 必须展开为精确码后，再更新 `role_permissions` 引用。自定义角色若绑定了旧通配码，迁移后应获得对应模块在旧版本中已存在的全部精确码（不含本版新增的 `agent:execute`、`model:execute`），不得丢失既有授权。
6. 新增 `viewer` 角色与缺失的权限码。
7. 删除旧权限码前，先完成引用迁移；迁移脚本需保证可重复执行。
8. 迁移完成后，任何用户都不应处于“零角色”状态；若存在，统一补 `viewer` 角色并记录日志。
9. **存量库专项路径**：对“已有业务数据但没有 `alembic_version` 表”的数据库（由 `init_data.py` 的 `create_all` 或 `bootstrap_db.py` 的 `stamp head` 产生），不得直接 `stamp head`。必须先执行结构补列与数据回填，或改造 `bootstrap_db.py` 为“先 `upgrade head` 再 `stamp head`”，并在启动前校验三列确实存在。否则会出现“版本已标记为最新、列却不存在”的 500 错误。
10. **迁移后断言**（不满足则迁移失败并回滚）：
    - 三个内置角色 `is_system=true`；
    - `admin` 角色权限集合恰好为 `{*}`；
    - `operator`、`viewer` 权限集合与 7.3.1、7.3.2 完全一致；
    - 不存在零角色用户；
    - 不存在引用已删除权限码的 `role_permissions` 记录；
    - 不存在旧权限码残留。
11. 迁移需同时兼容本地 SQLite 与可选的 MySQL 环境，并在两种环境各执行一次升级、回滚、再升级。
12. 迁移输出核对报告：内置角色数量、权限码数量、角色权限关联数量、零角色用户数量、旧码残留数量。

---

## 9. 接口变更清单

### 9.1 新增接口

| 方法 | 路径 | 权限 | 说明 |
|---|---|---|---|
| PUT | `/api/v1/users/{id}` | `user:update` | 编辑邮箱、启用状态 |
| POST | `/api/v1/users/{id}/reset-password` | `user:manage` | 管理员重置密码 |
| PUT | `/api/v1/users/me/password` | 仅登录 | 修改本人密码 |

### 9.2 修改接口

| 方法 | 路径 | 变更 |
|---|---|---|
| POST | `/api/v1/users` | 请求体新增 `role_ids`（必填，至少 1 个） |
| GET | `/api/v1/users/me` | 响应新增 `is_superuser`、`roles`、`permissions`、`last_login` |
| GET | `/api/v1/users`、`/users/search` | 响应项新增 `roles`、`is_superuser`、`last_login`；支持角色/状态筛选 |
| GET | `/api/v1/roles`、`/roles/search`、`/roles/{id}` | 响应新增 `is_system`、`user_count` |
| GET | `/api/v1/permissions`、`/permissions/search` | 响应新增 `is_system` |
| 全部受保护接口 | — | 增加登录态与权限码校验 |

> 分页约定：用户管理页使用 `/users/search`，角色管理页使用 `/roles/search`；`GET /users`、`GET /roles/` 保留为非分页接口，仅供下拉选择等场景。

### 9.3 关键请求/响应契约

#### 9.3.1 创建用户

请求：

```json
{
  "username": "zhangsan",
  "email": "zhangsan@example.com",
  "password": "******",
  "role_ids": [3],
  "is_active": true
}
```

约束：

- `role_ids` 必填，非空，所有 ID 必须存在。
- `is_active` 可选，默认 `true`。

#### 9.3.2 当前用户

响应 `data`：

```json
{
  "id": 2,
  "username": "zhangsan",
  "email": "zhangsan@example.com",
  "is_active": true,
  "is_superuser": false,
  "roles": [
    { "id": 3, "code": "viewer", "name": "只读用户" }
  ],
  "permissions": [
    "agent:view",
    "analytics:view",
    "dashboard:view",
    "knowledge:view",
    "model:view",
    "prompt:view",
    "provider:view",
    "tool:view"
  ],
  "last_login": "2026-12-02T10:00:00"
}
```

#### 9.3.3 编辑用户

请求：

```json
{
  "email": "new@example.com",
  "is_active": false
}
```

- 两个字段均可选，至少传一个。
- 不允许通过该接口改密码、用户名、角色、超级管理员标记。

#### 9.3.4 重置密码

请求：

```json
{
  "new_password": "******"
}
```

#### 9.3.5 修改本人密码

请求：

```json
{
  "old_password": "******",
  "new_password": "******"
}
```

#### 9.3.6 鉴权失败响应

未登录：

```json
{
  "code": 401,
  "message": "未登录或登录状态已失效",
  "data": null
}
```

无权限：

```json
{
  "code": 403,
  "message": "无权限执行此操作",
  "data": null
}
```

> 以上两种响应均使用 HTTP 200；缺少 `Authorization` 头、Bearer 格式错误也返回上述 401 结构，不返回 FastAPI 默认的 HTTP 401 + `detail`。

---

## 10. 错误码与响应规范

### 10.1 错误码

| 业务码 | HTTP 状态 | 含义 | 前端处理 |
|---|---|---|---|
| 401 | 200 | 缺少 Authorization 头、Bearer 格式错误、token 无效/过期、账号禁用、token_version 不匹配 | 清除 token 与权限上下文，跳转登录 |
| 403 | 200 | 已登录但无所需权限 | 提示无权限，不登出；可刷新权限上下文 |
| 400 | 200 | 参数错误、业务规则拒绝（零角色、内置角色、最后管理员等） | 展示后端 message |
| 404 | 200 | 资源不存在 | 展示后端 message |
| 500 | 500 | 服务器内部错误 | 展示通用错误提示 |

> **适用范围**：本表的 401/403 适用于所有受保护接口。登录接口 `/api/v1/auth/login` 继续使用既有登录错误码（10002 用户不存在、10003 密码错误、10004 账号禁用），不套用 401；登录成功后访问受保护接口时，禁用账号才返回 401。
>
> **错误码统一**：用户、角色、权限管理中的业务规则错误统一返回 400；现有 `30001`（用户不存在）、`30002`（角色不存在）等错误码在改造时统一为 400，避免前端维护多套错误分支。

### 10.2 响应格式

沿用项目统一格式，不改变外层结构：

```json
{
  "code": 200,
  "message": "success",
  "data": {}
}
```

- 鉴权失败时 `data` 为 `null`。
- 后端不因权限失败返回 HTTP 403，继续使用 HTTP 200 + 业务码，保持与现有前端客户端约定一致；前端必须同时支持业务码判断。
- 缺少 `Authorization` 头不得走 FastAPI 默认 HTTP 401；必须与业务码 401 的格式一致。
- 前端拦截器同时兼容 HTTP 401 与业务码 401，但后端承诺统一为 HTTP 200 + `code=401`。

### 10.3 日志要求

- 每次 403 记录一条 WARNING 日志：用户 ID、用户名、所需权限码、HTTP 方法、路径、时间。
- 不记录密码、token 原文。
- 401 不要求逐条 WARNING，避免日志噪音；可按需记录 DEBUG。

---

## 11. 兼容性与迁移

### 11.1 对现有前端的影响

| 影响 | 说明 | 处理要求 |
|---|---|---|
| 菜单变少 | 用户只能看到有权限的菜单 | 预期行为，需在发版说明中告知 |
| 创建用户表单 | 新增角色必选项 | 前端必须同步改造，否则创建请求被 400 拒绝 |
| 401 处理 | 后端返回业务码 401，当前客户端只处理 HTTP 401 | 前端必须补齐业务码 401 处理 |
| 用户列表字段 | 新增角色、超级管理员、最后登录 | 前端可逐步展示，不强制一次性全部用上 |
| 角色/权限字段 | 新增 `is_system`、`user_count` | 前端展示内置标记与用户数 |

**前端改造清单（本版必须完成）**：

| 改造项 | 说明 |
|---|---|
| 权限上下文 | 新增全局 `AuthContext` / `PermissionProvider`，登录后与启动时调用 `/users/me`，提供 `hasPermission` |
| 菜单过滤 | `DashboardLayout` 按权限过滤菜单与系统管理分组 |
| 路由守卫 | 新增 `PermissionGuard` 与 `/403` 路由，按 7.9.3 配置 |
| 按钮控制 | 新增 `Can` 组件或 `hasPermission` 条件渲染，覆盖 7.9.4 全部操作 |
| 用户管理页 | 创建表单增加角色必选；新增编辑邮箱/启用状态、重置密码；对自己禁用/删除/重置的入口不可用 |
| 角色管理页 | 权限矩阵按模块分组展示；展示 `is_system` 标记；内置角色删除按钮禁用；展示用户数 |
| 权限管理页 | 按模块分组；展示系统权限标记；自定义权限提示“未绑定接口” |
| 个人中心 | 新增修改密码表单；成功后强制登出 |
| 401/403 处理 | `apiClient` 补齐业务码 401；403 提示并刷新权限上下文 |

### 11.2 对现有调用方的影响

- 所有未携带 token 的脚本、调试工具、第三方调用将被 401 拒绝，这是本版的预期安全收紧。
- 发版前需通知所有使用接口的团队，并同步提供登录获取 token 的方式。

### 11.3 迁移顺序建议

1. 备份数据库，记录迁移前的角色、权限、关联数量。
2. 新增数据库字段（带 `server_default`）。
3. 回填内置角色与系统权限的 `is_system`；重建 `admin`、`operator`、`viewer` 权限。
4. 迁移旧权限码引用并拆分通配码，确认自定义角色授权不丢失。
5. 清理旧权限码。
6. 补齐零角色用户为 `viewer`。
7. 对“有数据、无 `alembic_version`”的存量库：先完成结构补列与回填，再 `stamp head`；或改造 `bootstrap_db.py` 为先 `upgrade head` 再 `stamp head`，并校验三列存在。
8. 执行迁移后断言（见 8.4 第 10 条）。
9. 启动后端，验证内置账号可登录且拥有全量权限。
10. 前端上线权限上下文、菜单/路由/按钮控制。
11. 按验收标准逐项回归。

### 11.4 回滚策略

- 代码回滚：恢复旧版本后端与前端。
- 数据库回滚：Alembic downgrade 删除新增字段；旧权限码是否恢复由迁移脚本决定，需在发版前验证 downgrade 可用。
- 回滚不改变用户密码；`token_version` 回滚后旧 token 仍按原逻辑校验。

---

## 12. 非功能需求

### 12.1 性能

- 单次鉴权新增查询不超过 3 条。
- 受保护接口 p95 延迟增加不超过 20ms。
- 不允许在权限校验中产生 N+1 查询。
- 角色/权限列表页在 1000 个权限码以内保持可用；超过时启用分页与模块筛选。

### 12.2 安全

- 后端是权限判定的唯一权威，前端隐藏不作为安全边界。
- JWT 不包含权限列表，降低信息泄露与撤权延迟。
- 密码继续使用 bcrypt，不得明文存储或记录日志。
- 所有管理类写操作必须有权限码保护。
- 密码重置、修改密码必须使旧 token 失效。
- 禁止通过接口修改 `is_superuser`。
- 移除现有登录服务与鉴权依赖中的 token 打印/日志，任何日志不得包含完整 JWT。
- 禁止删除或禁用最后一个启用的超级管理员。

### 12.3 可维护性

- 权限码清单集中维护，后端、种子数据、前端路由共用同一份定义。
- 新增业务模块时，必须同时提交：权限码、接口鉴权、种子数据、前端路由与按钮权限、验收用例。
- 权限码命名不得复用已废弃含义；废弃权限码通过迁移清理。
- 受保护接口必须显式声明权限码；只有 7.8.1、7.8.2 白名单接口可以无权限码。
- 新增接口若未声明权限码，视为缺陷；测试阶段枚举全部路由并断言非白名单接口均已声明权限码。

### 12.4 可观测性

- 403 日志包含用户、权限码、路径，便于排查“为什么我看不到/点不了”。
- 权限变更操作（分配角色、分配权限、重置密码、启用/禁用）记录 INFO 日志，包含操作者与目标对象。
- 本版不落地审计日志表，后续版本接入 `/system/audit`。

### 12.5 可用性

- 权限上下文加载失败时，不应让用户停留在空白页；应提示并允许重新登录。
- 403 页面需说明“请联系管理员分配权限”，并提供返回入口。
- 菜单隐藏后，若用户通过历史书签访问，必须进入 403 页面而不是报错白屏。

---

## 13. 验收标准

### 13.1 认证与授权

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-01 | 未携带 `Authorization` 头请求 `GET /api/v1/agents` | 返回 HTTP 200 + `code=401`，前端跳转登录；不得返回 HTTP 401 + `detail` |
| AC-02 | 使用过期 token 请求任意受保护接口 | 返回 `code=401`，前端清除 token |
| AC-03 | `viewer` 用户请求 `GET /api/v1/agents` | 返回 200，正常返回列表 |
| AC-04 | `viewer` 用户请求 `POST /api/v1/agents` | 返回 `code=403`，资源未被创建 |
| AC-05 | `operator` 用户请求 `DELETE /api/v1/agents/{id}` | 返回 `code=403`，资源未被删除 |
| AC-06 | `operator` 用户请求 `PUT /api/v1/agents/{id}` | 返回 200，修改成功 |
| AC-07 | 超级管理员请求任意受保护接口 | 全部放行 |
| AC-08 | 自定义角色仅含 `agent:view`，请求 `GET /api/v1/agents/{id}/versions` | 返回 200 |
| AC-09 | 自定义角色被分配 `agent:delete`，请求 `DELETE /api/v1/agents/{id}` | 返回 200 |

### 13.2 立即生效

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-10 | 用户 A 在线，管理员移除其角色的 `knowledge:update`，A 下一次请求 `PUT /knowledge-bases/{id}` | 返回 403 |
| AC-11 | 用户 A 在线，管理员给其新增 `operator` 角色，A 下一次请求创建 Agent | 返回 200 |
| AC-12 | 管理员修改角色权限后，无需目标用户重新登录 | 下一次请求即生效 |

### 13.3 用户管理

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-13 | 创建用户不传 `role_ids` | 返回 400，用户未创建 |
| AC-14 | 创建用户传不存在的角色 ID | 返回 400，用户未创建 |
| AC-15 | 创建用户并分配 `viewer` | 创建成功，列表显示角色 |
| AC-16 | 给用户分配空角色列表 | 返回 400，角色不变 |
| AC-17 | 禁用用户后，该用户下一次请求 | 返回 401 |
| AC-18 | 管理员重置用户密码后，用户旧 token 请求 | 返回 401，需重新登录 |
| AC-19 | 用户修改本人密码，旧密码错误 | 返回 400 |
| AC-20 | 用户修改本人密码成功 | 当前 token 失效，前端回到登录页 |

### 13.4 保护规则

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-21 | 删除内置 `admin` 角色 | 返回 400，角色保留 |
| AC-22 | 删除仍有用户绑定的自定义角色 | 返回 400，角色保留 |
| AC-23 | 删除当前登录用户 | 返回 400，用户保留 |
| AC-24 | 禁用最后一个启用的超级管理员 | 返回 400，状态不变 |
| AC-25 | 删除系统权限 | 返回 400，权限保留 |
| AC-26 | 删除仍被角色引用的自定义权限 | 返回 400，权限保留 |
| AC-27 | 修改内置角色 code | 返回 400，code 不变 |
| AC-28 | 给内置 `admin` 角色重新分配权限 | 返回 400，权限仍为 `{*}` |
| AC-29 | 当前登录用户禁用自己 | 返回 400，状态不变 |
| AC-30 | 删除最后一个启用的超级管理员 | 返回 400，用户保留 |
| AC-31 | 将 `*` 分配给非 `admin` 角色 | 返回 400，角色权限不变 |
| AC-32 | 管理员重置自己的密码 | 返回 400，密码不变 |
| AC-33 | 非超级管理员修改自己的角色 | 返回 400，角色不变 |
| AC-34 | 非超级管理员修改自己所属角色的权限 | 返回 400，权限不变 |

### 13.5 前端权限

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-35 | `viewer` 登录后查看侧边栏 | 不显示系统管理与无 `view` 权限的菜单 |
| AC-36 | `viewer` 直接访问 `/system/users` | 显示 403 页面，不渲染用户管理内容 |
| AC-37 | `viewer` 打开 Agent 列表 | 不显示“新建”“编辑”“删除”按钮 |
| AC-38 | `operator` 打开 Agent 列表 | 显示“新建”“编辑”，不显示“删除” |
| AC-39 | 用户权限被移除后点击旧页面按钮 | 后端返回 403，前端提示无权限并刷新权限上下文 |
| AC-40 | 无任何页面权限的用户登录 | 进入 403 页面，不出现空白页 |
| AC-41 | token 过期（后端业务码 401） | 前端清除 token 并跳转登录，不只停留在报错 |
| AC-42 | `GET /users/me` 返回 `is_superuser`、`roles`、`permissions` | 字段齐全；超级管理员 `permissions` 为 `["*"]` |
| AC-43 | 查看角色列表与权限列表 | 角色返回 `is_system`、`user_count`；权限返回 `is_system` |
| AC-44 | `operator` 直接访问 `/models/:id/test` | 进入 403；`admin` 可正常访问 |

### 13.6 契约与迁移

| 编号 | 场景 | 预期结果 |
|---|---|---|
| AC-45 | 登录接口使用错误密码/禁用账号 | 返回既有 10003/10004，不套用 401 |
| AC-46 | 在“有业务数据、无 `alembic_version`”的存量库执行升级 | 成功补列并回填；启动后接口不因缺列报 500 |
| AC-47 | 迁移前签发、不含 `ver` 的 token，用户 `token_version=0` | 可继续访问受保护接口 |
| AC-48 | 禁用用户后重新启用，使用禁用前 token 请求 | 返回 401，必须重新登录 |
| AC-49 | 迁移后核对内置角色与权限 | `admin` 权限为 `{*}`；`operator`、`viewer` 与默认集一致；无旧码残留、无零角色用户 |
| AC-50 | 枚举全部后端路由，检查权限声明 | 除 7.8.1、7.8.2 白名单外，所有路由均声明权限码 |

---

## 14. 测试建议

### 14.1 后端

1. **权限判断单元测试**：超级管理员、`*`、精确匹配、无权限、空权限。
2. **接口矩阵集成测试**：至少覆盖三个内置角色 × 各模块代表性接口（列表、创建、删除、测试）。
3. **用户管理测试**：零角色、无效角色、禁用、重置密码、修改密码。
4. **保护规则测试**：内置角色、最后超级管理员、当前用户、系统权限、被引用权限。
5. **token_version 测试**：密码变更后旧 token 失效；禁用后重新启用旧 token 仍失效；角色变更不影响 token。
6. **迁移测试**：在含旧权限码的数据库上执行迁移，验证引用不丢失、无零角色用户、内置角色 `is_system=true`、admin 权限为 `{*}`。
7. **存量库测试**：在“有数据、无 alembic_version”的库上执行升级，验证补列与回填成功。
8. **路由清单测试**：枚举全部路由，断言非白名单接口均声明权限码。

### 14.2 前端

1. 三种内置角色分别登录，核对菜单、路由、按钮。
2. 直接输入 URL 验证 403 页面。
3. 模拟业务码 401，验证自动登出。
4. 模拟 403，验证提示与权限刷新。
5. 创建用户表单未选角色时禁止提交。
6. 用户管理页对自己禁用/删除的入口应不可用。
7. 角色权限矩阵保存后，重新登录与不重新登录两种情况下均按新权限生效。

### 14.3 回归范围

- 登录、验证码、当前用户信息。
- 用户/角色/权限 CRUD。
- Agent/Prompt/知识库/工具/模型/供应商的核心 CRUD。
- 知识库上传、检索测试。
- 前端构建与 lint。

---

## 15. 风险与假设

| 编号 | 风险/假设 | 影响 | 应对 |
|---|---|---|---|
| R1 | 现有未鉴权调用方在发版后被 401 拒绝 | 调试脚本、内部工具中断 | 发版前通知；提供登录获取 token 的说明 |
| R2 | 旧权限码迁移遗漏 | 角色权限丢失或错配 | 使用 7.1.4 映射表；迁移前备份；迁移后核对角色权限数量 |
| R3 | 内置角色被误删导致无人可管理 | 系统锁死 | `is_system` + 最后超级管理员保护 + 种子数据兜底 |
| R4 | 前端权限上下文过期 | 菜单与后端不一致 | 收到 403 时刷新上下文；后端始终权威 |
| R5 | 每次请求实时查权限带来性能压力 | 接口延迟上升 | 限制查询条数；索引 `user_roles.user_id`、`role_permissions.role_id`；后续可评估带失效机制的缓存 |
| R6 | SQLite 与 MySQL 迁移行为差异 | 迁移失败 | 两种环境均执行迁移测试；使用 Alembic 标准操作 |
| R7 | 管理员把 `operator`/`viewer` 权限改坏 | 岗位权限异常 | 提供恢复默认权限的运维脚本或文档；内置角色权限变更记录日志 |
| R8 | `user:manage` / `role:manage` 持有者给他人授予高权限 | 横向提权 | 本版将其视为高信任权限；通过角色设计限制授予范围，后续版本增加“不能授予自己未拥有的权限”与审批流 |

**假设**：

- 平台为公司内部单团队使用，本期不需要部门/租户隔离。
- 用户规模在千人以内，角色数量在百级以内，权限码在百级以内。
- 现有登录方式（账号密码 + 验证码）保持不变。
- 前端所有页面均通过统一 `apiClient` 访问后端，便于统一处理 401/403。

---

## 16. 后续版本路线

| 版本 | 主题 | 说明 |
|---|---|---|
| V2.1 | 审计与 API Key | 权限变更审计日志、API Key 鉴权与权限绑定 |
| V3 | 数据归属隔离（方案 B） | 非管理员只能操作自己创建的资源；管理员可看全部 |
| V4 | 组织/租户隔离（方案 C） | 部门、租户维度；跨租户数据隔离 |
| 后续 | 权限审批流、SSO | 高风险权限变更双人审批；企业统一登录 |

---

## 17. 附录

### 17.1 附录 A：权限码速查

| 模块 | 权限码 |
|---|---|
| 全局 | `*` |
| 工作台 | `dashboard:view` |
| Agent | `agent:view`、`agent:create`、`agent:update`、`agent:delete`、`agent:publish`、`agent:manage`、`agent:execute` |
| 模型 | `model:view`、`model:create`、`model:update`、`model:delete`、`model:execute` |
| 供应商 | `provider:view`、`provider:create`、`provider:update`、`provider:delete`、`provider:execute` |
| Prompt | `prompt:view`、`prompt:create`、`prompt:update`、`prompt:delete`、`prompt:publish` |
| 知识库 | `knowledge:view`、`knowledge:create`、`knowledge:update`、`knowledge:delete`、`knowledge:execute` |
| 工具 | `tool:view`、`tool:create`、`tool:update`、`tool:delete`、`tool:execute` |
| 对话日志 | `conversation:view`、`conversation:update`（预留） |
| 数据统计 | `analytics:view`（预留） |
| 用户 | `user:view`、`user:create`、`user:update`、`user:delete`、`user:manage` |
| 角色 | `role:view`、`role:create`、`role:update`、`role:delete`、`role:manage` |
| 权限 | `permission:view`、`permission:create`、`permission:update`、`permission:delete` |
| API Key | `api_key:view`、`api_key:create`、`api_key:update`、`api_key:delete`（预留） |
| 审计日志 | `audit:view`（预留） |
| 告警规则 | `alert:view`、`alert:manage`（预留） |
| 系统配置 | `settings:view`、`settings:update`（预留） |

### 17.2 附录 B：内置角色权限对照

| 模块 | 动作 | admin | operator | viewer |
|---|---|---|---|---|
| 工作台 | view | ✅ | ✅ | ✅ |
| Agent | view | ✅ | ✅ | ✅ |
| Agent | create | ✅ | ✅ | ❌ |
| Agent | update | ✅ | ✅ | ❌ |
| Agent | delete | ✅ | ❌ | ❌ |
| Agent | publish | ✅ | ✅ | ❌ |
| Agent | manage | ✅ | ✅ | ❌ |
| Agent | execute | ✅ | ✅ | ❌ |
| 模型 | view | ✅ | ✅ | ✅ |
| 模型 | create/update/delete | ✅ | ❌ | ❌ |
| 模型 | execute | ✅ | ❌ | ❌ |
| 供应商 | view | ✅ | ✅ | ✅ |
| 供应商 | create/update/delete/execute | ✅ | ❌ | ❌ |
| Prompt | view | ✅ | ✅ | ✅ |
| Prompt | create/update/publish | ✅ | ✅ | ❌ |
| Prompt | delete | ✅ | ❌ | ❌ |
| 知识库 | view | ✅ | ✅ | ✅ |
| 知识库 | create/update/execute | ✅ | ✅ | ❌ |
| 知识库 | delete | ✅ | ❌ | ❌ |
| 工具 | view | ✅ | ✅ | ✅ |
| 工具 | create/update/execute | ✅ | ✅ | ❌ |
| 工具 | delete | ✅ | ❌ | ❌ |
| 对话日志 | view | ✅ | ✅ | ✅ |
| 对话日志 | update | ✅ | ✅ | ❌ |
| 数据统计 | view | ✅ | ✅ | ✅ |
| 用户 | view | ✅ | ✅ | ❌ |
| 用户 | create/update/delete/manage | ✅ | ❌ | ❌ |
| 角色 | view | ✅ | ✅ | ❌ |
| 角色 | create/update/delete/manage | ✅ | ❌ | ❌ |
| 权限 | view | ✅ | ✅ | ❌ |
| 权限 | create/update/delete | ✅ | ❌ | ❌ |
| 系统其他模块 | 全部 | ✅ | ❌ | ❌ |

### 17.3 附录 C：页面与权限对照

| 页面/路由 | 所需权限 |
|---|---|
| `/` 工作台 | `dashboard:view` |
| `/agents` | `agent:view` |
| `/agents/create` | `agent:create` |
| `/agents/:id` | `agent:view` |
| `/agents/:id/edit` | `agent:update` |
| `/agents/:id/test` | `agent:execute` |
| `/agents/:id/versions` | `agent:view` |
| `/agents/:id/monitor` | `agent:view` |
| `/models` | `model:view` |
| `/models/create` | `model:create` |
| `/models/:id/edit` | `model:update` |
| `/models/:id/test` | `model:execute` |
| `/models/providers` | `provider:view` |
| `/prompts` | `prompt:view` |
| `/prompts/create` | `prompt:create` |
| `/prompts/:id/edit` | `prompt:update` |
| `/prompts/:id/versions` | `prompt:view` |
| `/knowledge` | `knowledge:view` |
| `/knowledge/create` | `knowledge:create` |
| `/knowledge/:id` | `knowledge:view` |
| `/knowledge/:id/documents` | `knowledge:view` |
| `/knowledge/:id/segments` | `knowledge:view` |
| `/knowledge/:id/test` | `knowledge:execute` |
| `/tools` | `tool:view` |
| `/tools/create` | `tool:create` |
| `/tools/:id` | `tool:view` |
| `/conversations` | `conversation:view` |
| `/conversations/:id` | `conversation:view` |
| `/analytics` | `analytics:view` |
| `/analytics/costs` | `analytics:view` |
| `/analytics/evaluation` | `analytics:view` |
| `/system/users` | `user:view` |
| `/system/roles` | `role:view` |
| `/system/permissions` | `permission:view` |
| `/system/api-keys` | `api_key:view` |
| `/system/audit` | `audit:view` |
| `/system/alerts` | `alert:view` |
| `/system/settings` | `settings:view` |
| `/profile` | 仅登录 |
| `/settings` | 仅登录 |
| `/403` | 仅登录（无权限提示页） |

### 17.4 附录 D：需求追溯表

| 目标 | 对应章节 | 验收标准 |
|---|---|---|
| G1 认证授权 | 6.2、6.3、7.8、10 | AC-01 ~ AC-09、AC-50 |
| G2 权限码规范 | 7.1、7.2、8.3、8.4 | AC-03 ~ AC-09、AC-46、AC-49 |
| G3 立即生效 | 6.4、7.10 | AC-10 ~ AC-12 |
| G4 新建用户闭环 | 7.4.1、7.4.3 | AC-13 ~ AC-16、AC-42、AC-43 |
| G5 前端权限 | 7.9 | AC-35 ~ AC-44 |
| G6 账号生命周期 | 7.4.4、7.4.5、7.10 | AC-17 ~ AC-20、AC-45、AC-47、AC-48 |
| G7 防锁死 | 7.11 | AC-21 ~ AC-34 |

---

## 18. 评审记录

| 评审轮次 | 评审人 | 日期 | 结论 | 备注 |
|---|---|---|---|---|
| 自动审核 | Claude（需求自检 + 独立审核员） | 2026-12-02 | 需修改后通过，已修订 | 已处理阻塞项 B1–B7 与建议项 S1–S8 |
| 用户评审 | 项目负责人 | 2026-12-02 | 通过 | 批准提交并推送 |

---

> 本文件为需求对齐文档，不包含任何实现代码。代码实现须在本文档评审通过后另行制定开发计划。
