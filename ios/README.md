# 日句 — 原生 iOS 客户端

这是 `japanese-syntax-coach` 网站的原生 iOS 客户端。它复用现有的 Next.js / Supabase 后端，
但首页、情境练习、答题、进度、订阅和账户全部是原生 SwiftUI 界面。网站本身保持不变，仍然使用
Cookie 认证并继续对外提供服务。

## 目录结构

```text
ios/
├── project.yml                       # XcodeGen 工程定义（project.pbxproj 由它生成）
├── README.md                         # 本文件
├── JapaneseSyntaxCoach/
│   ├── AppConfiguration.swift        # Bundle ID、商品 ID、Supabase 坐标
│   ├── AppEnvironment.swift          # 共享的 auth / storeKit / learning 服务
│   ├── ContentView.swift             # 根视图：首启引导 → 标签页 / 登录
│   ├── OnboardingView.swift          # 首启引导流程
│   ├── StoreKitManager.swift         # 交易监听、待同步队列、账号归属
│   ├── Auth/                         # 邮箱密码、验证码、重置、Apple 登录
│   ├── Billing/                      # StoreKit 2 订阅、待同步队列、账户与订阅页
│   ├── Learning/                     # 情境练习、判分、答题、离线答案队列、进度
│   ├── Models/                       # 练习数据模型
│   ├── Networking/                   # Bearer 鉴权的 API 客户端
│   ├── Onboarding/                   # 旧引导插图，已从构建中排除
│   ├── Resources/                    # 内置题库 JSON、合成语音、音频清单和许可署名
│   └── Assets.xcassets               # 图标与颜色资源
└── JapaneseSyntaxCoachTests/         # XCTest 单元测试
```

## 环境要求

- macOS（构建 `202612160002` 使用 Xcode 26.6）
- XcodeGen（`brew install xcodegen`）
- iOS 16.0+ 部署目标，Bundle ID `com.juxintong.nihongo`
- Swift Package：`supabase/supabase-swift`，精确版本 `2.39.0`（`Package.resolved` 已提交）

## 生成工程与构建

工程文件由 XcodeGen 生成，**不要手工编辑 `project.pbxproj`**。每次新增或删除 Swift 文件后
都必须重新生成并提交 `project.pbxproj`，否则提交态无法编译。

```bash
# 在仓库根目录执行
xcodegen generate --spec ios/project.yml

# Debug 构建 + 运行单元测试
xcodebuild test \
  -project ios/JapaneseSyntaxCoach.xcodeproj \
  -scheme JapaneseSyntaxCoach \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  CODE_SIGNING_ALLOWED=NO

# Release 模拟器构建
xcodebuild \
  -project ios/JapaneseSyntaxCoach.xcodeproj \
  -scheme JapaneseSyntaxCoach \
  -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## 必填的构建设置

`SUPABASE_URL` 与 `SUPABASE_ANON_KEY` 在 `ios/project.yml` 中默认为空，仓库里**不存放任何
凭据**。缺少或填错时应用不会崩溃，而是进入“未配置”状态并给出说明。

| 设置 | 说明 |
| --- | --- |
| `SUPABASE_URL` | Supabase 项目地址，必须是 `https://` 开头 |
| `SUPABASE_ANON_KEY` | Supabase anon key（公开 key，可随 App 分发） |

命令行覆盖示例：

```bash
xcodebuild -project ios/JapaneseSyntaxCoach.xcodeproj -scheme JapaneseSyntaxCoach \
  -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  SUPABASE_URL='https://<project>.supabase.co' \
  SUPABASE_ANON_KEY='<anon key>' \
  CODE_SIGNING_ALLOWED=NO build
```

若用 `.xcconfig` 配置地址，写作 `SUPABASE_URL = https:/$()/<project>.supabase.co`，避免 `//` 被解析为注释。上面的命令行方式仍直接使用完整的 `https://` 地址。归档后检查 App 的 `Info.plist` 中地址是否完整。

匿名 key 之外的服务端凭据（service role key、Apple 私钥）**永远不能**放进 App。

## 需要在 Supabase / Apple 后台完成的手工配置

1. Supabase **Authentication → URL Configuration**：把 `nihongo://auth-callback` 加入
   Redirect URLs 白名单，否则邮件验证码链接与密码重置链接无法回到 App。
2. Supabase **Authentication → Providers**：启用 Apple provider 并填入 Apple 的
   Service ID / 密钥，App 的「通过 Apple 登录」才会生效。
3. Apple Developer 账号：App ID `com.juxintong.nihongo` 需要开启 **Sign in with Apple**
   能力，Provisioning Profile 里必须包含该能力。
4. App Store Connect：创建两个自动续期订阅商品（见下表），并创建订阅组。

## 商品与后端契约

| 项目 | 值 |
| --- | --- |
| 月付商品 | `com.juxintong.nihongo.monthly` |
| 年付商品 | `com.juxintong.nihongo.yearly` |
| 购买凭据提交 | `POST /api/apple/entitlements`，请求体 `{ "signedTransaction": "<JWS>" }` |
| 会员状态 | `GET /api/membership`（**唯一**的会员状态来源，客户端不自行推导） |
| 账号删除 | 本地 iOS 入口及服务端 `POST /api/account/delete` 暂不可用；本地服务端返回 503，尚未部署 |

上线前必须将服务端环境变量 `APPLE_SUBSCRIPTION_PRODUCT_IDS` 配置为包含上面两个商品 ID 的逗号分隔列表，并核对实际部署配置。本地服务端对账号 token 有效的交易在列表为空时抛出配置错误；不在非空列表中的商品以 `unknown-product` 被拒绝。账号 token 无效时会更早返回未更新；本地通知入口对有交易但未更新的结果返回 503，但这不保证通知持久保存或重试，其他通知处理缺口仍待解决。此改动尚未部署，线上行为须单独核实。

## 购买与同步的约定

- 价格与周期**只**从 StoreKit 读取，界面里不硬编码任何价格。
- 设计目标是在服务端确认接受或确认重复后才 `finish`，其他结果保留交易以供恢复；但队列写入失败及交易冲突仍有未解决的持久化缺口，不能保证所有记录都已安全保存或可重放。
- 队列按账号分区，交易的 Apple `appAccountToken` 用于确定归属；无归属记录不得推断为当前账号。跨账号交易冲突、持久冻结和完整证据保全仍未解决，不能将当前实现视为已证明隔离安全。
- 服务端比较 `appAccountToken` 与登录账号时**忽略大小写**：Apple 只保证它是一个 UUID 字符串，
  而 Supabase 用户 ID 是小写，大小写敏感比较会把本人购买误判成账号不匹配。
- 当前本地账号删除入口关闭，不会执行删除或购买队列清理。删除恢复机制完成并验证前，不得清除归属不明或待同步的购买记录；线上行为仍需单独核实。

## 内置情境练习（构建 202612160002）

本构建在所有发行地区只读取安装包中的 `builtin-japanese-syntax.json` 和 `JapaneseAudio/`。登录后从「练习」进入当前情境，可以答题、听写组句或查看例句与用法。登录、进度同步和会员服务仍需要网络。客户端不读取远程课程清单、书库目录或旧课程缓存，也没有内容导入和下载入口。更新题库或音频需要重新构建并发布 iOS 版本。

原稿为 `content/beginner/drafts.tsv`。使用现有资源构建时无需重新生成题库。若修改原稿，按[内置练习构建与核验步骤](../content/beginner/README.md)生成本地资源、运行测试和归档。已生成本次归档时，在仓库根目录执行以下命令即可复核。

```sh
python3 scripts/apple-review/verify-content-origin.py \
  --archive build/apple-review/JapaneseSyntaxCoach-202612160002.xcarchive
```

核验脚本会在临时目录从原稿重建题库和语音，与源码资源及归档对照，最后输出 JSON。运行时需要 Python 3、Homebrew 安装的 `open-jtalk`、支持 `libmp3lame` 的 FFmpeg 和本地 Git 历史中的 `63c81f9`。核验不依赖 Supabase 发布凭据。

## 历史版本的教材库上架流程

> 仅供维护带「教材库」入口的旧版客户端。以下命令涉及旧版线上数据，均不属于构建 `202612160002` 的发布流程。上传到 Supabase Storage 不会更改当前构建中的内容。

旧版用户从首页点「教材库」查看已上架的教材，点「下载」后可离线打开。

1. 复制 `docs/textbook-example.json` 制作一份教材 JSON。给每本书分配固定的 `textbook.id`，用小写字母、数字和连字符，首位使用字母或数字。保留正在使用的课次和题目 ID。选择题和助词题至少提供两个选项。例如选项为 `["は","を"]` 时，答案写成 `"を"`。选项为 `["A：は","B：を"]` 时，答案可写 `"B"` 或 `"を"`。
2. 在仓库根目录打开终端。下面以 `~/Downloads/my-book.json` 为稿件、`1` 为这本教材的首个版本号。使用 Node.js 22.15 或以上版本并先安装项目 npm 依赖。第一条命令在本地校验，第二条使用项目根目录 `.env` 中的 `NEXT_PUBLIC_SUPABASE_URL` 和 `SUPABASE_SERVICE_ROLE_KEY` 发布。

   ```sh
   node scripts/textbook/publish-book.mjs ~/Downloads/my-book.json 1
   node --env-file=.env scripts/textbook/publish-book.mjs ~/Downloads/my-book.json 1 --upload
   ```

3. 在 iPhone 打开「教材库」并下拉刷新，点新书旁的「下载」。修订同一本书时保持 ID，并把命令中的教材版本号改为 `2`、`3` 等。脚本先上传教材，再合并线上目录。中断后可重试相同稿件和版本。如有遗留的 `library/publish.lock`，确认发布进程已结束后在 Storage 删除该锁再重试。

### 旧版在 Supabase Dashboard 手动上传

在 Storage 的 `japanese-practice` 桶下载最新的 `library/catalog.json`，保存为 `~/Downloads/catalog.json`。运行下面的命令生成两个待上传的文件，目录中会保留已有教材。

```sh
node scripts/textbook/publish-book.mjs ~/Downloads/my-book.json 1 \
  --catalog ~/Downloads/catalog.json --output build/book-upload
```

先将 `build/book-upload/library/books/<教材ID>/1/course.json` 上传至同一个桶中的 `library/books/<教材ID>/1/course.json`。每个版本使用独立的文件夹。再用生成的 `build/book-upload/library/catalog.json` 替换桶中的 `library/catalog.json`，目录文件的缓存时间设为 0 秒。手动上传期间若另有人发布了教材，重新下载最新目录并生成文件后再替换。新建环境时可用 `{"schemaVersion":1,"books":[]}` 初始化目录。

带远程更新功能的旧版还会读取同一个桶的 `manifest.json`。旧版清单发布方法见[历史版本的线上发布流程](../content/beginner/README.md#历史版本的线上发布流程)。

## 相关文档

- 发布前检查清单：`docs/ios/app-store-launch-checklist.md`
- App Store 元数据草稿：`docs/ios/app-store-metadata-draft.md`
- 测试矩阵：`docs/ios/test-matrix.md`
- 自动化验证日志：`artifacts/ios/validation.log`
- App 实际使用的隐私清单：`ios/JapaneseSyntaxCoach/PrivacyInfo.xcprivacy`。`docs/ios/PrivacyInfo.xcprivacy` 是旧参考副本，不是当前 App 构建使用的清单；上架前仍须核对实际归档、数据处理及 App Store Connect 隐私信息。
