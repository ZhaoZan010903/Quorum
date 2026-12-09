<div align="center">
  <a href="https://github.com/ZhaoZan010903/Quorum">
    <img src="./assets/hero-banner.svg" alt="Quorum — Multi-AI Collaborative Desktop IDE" width="100%" />
  </a>

  <br />
  <br />

  <p>
    <a href="#-为什么造-quorum"><strong>为什么造它</strong></a>
    &nbsp;&nbsp;·&nbsp;&nbsp;
    <a href="#-双模式工作流引擎"><strong>双模式引擎</strong></a>
    &nbsp;&nbsp;·&nbsp;&nbsp;
    <a href="#-quorum-的五条铁律"><strong>五条铁律</strong></a>
    &nbsp;&nbsp;·&nbsp;&nbsp;
    <a href="#-实测探测与真实开工实录"><strong>真实探测与实录</strong></a>
    &nbsp;&nbsp;·&nbsp;&nbsp;
    <a href="#-30-秒从源码打出单包"><strong>一键构建</strong></a>
  </p>

  <p>
    <img src="https://img.shields.io/badge/Rust-Headless%20Engine-090D16?style=for-the-badge&logo=rust&logoColor=2DD4BF" alt="Rust" />
    <img src="https://img.shields.io/badge/Flutter-3.50%20Native%20Win32-090D16?style=for-the-badge&logo=flutter&logoColor=38BDF8" alt="Flutter" />
    <img src="https://img.shields.io/badge/Zero%20WebView2-Pure%20Impeller%20UI-090D16?style=for-the-badge&logo=windows11&logoColor=5EEAD4" alt="Native Desktop" />
    <img src="https://img.shields.io/badge/Verified-20%20Rust%20%2B%207%20Flutter-090D16?style=for-the-badge&logo=checkmarx&logoColor=34D399" alt="Tests Passing" />
  </p>
</div>

<br />

> **「你缺的从来不是第 101 个更聪明的聊天框——你缺的是一个能帮你管住一屋子 AI 的 Leader。」**

---

## ⚡ 为什么造 Quorum？

装了 Antigravity (`agy`)、Codex、Claude Code、Hermes、Gemini CLI，又配了一堆 DeepSeek / Ollama API——结果写个软件，人反而变成了最累的「**AI 人肉路由器**」：

<table>
  <tr>
    <th align="left" width="50%">😵 以前：你是 AI 的保姆</th>
    <th align="left" width="50%">🚀 现在：你是只说一句话的甲方</th>
  </tr>
  <tr>
    <td valign="top">
      <br />
      • 开 4 个黑框终端，把 A 的架构方案 Ctrl+C 贴给 B 写前端<br /><br />
      • 写完一跑满屏报错，自己翻日志、截堆栈、再贴回 C 救火<br /><br />
      • 刚配好一个 CLI，界面亮着假绿灯，一发任务才报 <code>none connected</code><br /><br />
      • 模型名和思考强度糊成一锅粥，官方 MCP 插件开不开全靠盲猜
      <br /><br />
    </td>
    <td valign="top">
      <br />
      • <b>一句话丢进工作台</b>，Leader 按成员能力自己排节点、开圆桌定方案<br /><br />
      • Leader <b>亲手给每个 Worker 写专属提示词</b>，并行写代码 + 同节点多人联调<br /><br />
      • QA 检验门自动跑静态检查 + 构建命令 + AI 打分，<b>没过自动打回修到通过</b><br /><br />
      • <b>全自动只交最后成果</b>，或者切到「关键节点给我看」亲自拍板
      <br /><br />
    </td>
  </tr>
</table>

---

## 🧠 双模式工作流引擎

主界面围绕 **工作台 · 工作流 · 团队 · 设置** 四大原生视图与一体式极简外壳卡片展开；内置 **AI 娘圆桌立绘剧场**（可一键切换为极简模式），让多 AI 角色以拟人化立绘、实时表情与消息光弧在圆桌上真实交锋。底层由纯无头 Rust 引擎驱动双模式工作流：

<div align="center">
  <img src="./assets/workflow-blueprint.svg" alt="Quorum Dual-Mode Orchestration Graph" width="100%" />
</div>

<br />

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🧭 模式一 · Leader 自主规划（默认 · 绝不固定死板）</h3>
      你只管选定 Leader 和团队成员（比如 <code>GPT-6.2-ASTRA</code>、<code>Neon1</code>、<code>Neon2</code>、<code>Opus</code>），然后直接提需求：
      <ul>
        <li><b>无固定流水线，因事现场画图</b>：Phase 0 由 Leader 根据任务复杂度与成员能力动态生成节点——简单修 Bug 可能 3 节点跳过圆桌闪电交付，复杂软件则自动编排圆桌、并行开发、多人联调与多轮 QA 回环，并实时推送展示。</li>
        <li><b>打破 1 对 1 死板分工</b>：同一成员可负责多个节点，<b>同一节点也能让多名成员接力协作</b>。</li>
        <li><b>圆桌按需嵌入流程</b>：当任务需要方案博弈时，多 Agent 围绕「各自观点 → 技术选型 → 原型设计」自由讨论，支持结束后暂停交你过目。</li>
        <li><b>提示词透明可控</b>：Leader 为每个模块生成的 <code>workerPrompt</code> 直接外显，支持透视、在线编辑与模块改派。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🧩 模式二 · 用户自建多套工作流库</h3>
      想要一套百试百灵的团队固定流水线？在「设置 → 工作流编排与模板库」亲手画棋盘：
      <ul>
        <li><b>6 类自由节点</b>：<code>圆桌共议</code> · <code>Leader 派工</code> · <code>并行开发</code> · <code>专员/多人协作</code> · <code>质量检验与回环</code> · <code>人工审阅闸门</code>。</li>
        <li><b>多套命名模板</b>：支持「另存为新工作流 / 原地更新 / 删除」，回到工作台「流程」菜单一键切换。</li>
        <li><b>三种不通过路由</b>：打回缺陷归属 Worker 修复、交给指定角色统一修、或携带缺陷报告直接回跳任意上游节点重做。</li>
        <li><b>断点续跑</b>：中途因网络或额度中断？点击「<b>从断点重试</b>」，自动跳过已通过节点直接续跑。</li>
      </ul>
    </td>
  </tr>
</table>

---

## 🔥 Quorum 的五条铁律

> 这不是功能清单，这是我们在做这个软件时踩完所有坑后立下的规矩。

| # | 铁律 | 为什么绝不妥协 |
| :---: | :--- | :--- |
| **`01`** | **绝不演戏，绝不亮假绿灯** | 检测到可执行文件不叫「可用」。Quorum 并发实测真实认证、密钥、5h/周剩余额度与插件状态；Hermes 没配模型就直说 `未配置密钥` 并把 `hermes setup` 放进复制按钮，绝不滥竽充数。 |
| **`02`** | **CLI 和 HTTP API 绝不混为一谈** | **本地 Agent CLI**（直接改文件、跑测试、调用官方插件/MCP）与 **模型 HTTP API**（OpenAI / Anthropic / DeepSeek / Ollama 纯推理）在设置与选择器里彻底分家，清清楚楚。 |
| **`03`** | **PowerShell 不是大模型** | 命令行终端不配冒充 AI 混进模型下拉框。PowerShell 只老老实实待在右侧「工程抽屉」里干构建、测脚本和 Git 的活。 |
| **`04`** | **Leader 不当复读机** | 真正的 Leader 不只是把你的原话转发给 Workers，而是汇总圆桌共识、定好接口契约，按每位成员的特长写好专属开发提示词并盯到 QA 通过。 |
| **`05`** | **纯原生桌面端，告别 WebView2 与黑框** | 彻底剥离 WebView2，采用原生 Flutter Windows Desktop (`Quorum.exe`) 搭配零窗口无头 Rust 引擎 (`quorum_engine.exe`，`PE Subsystem=2`)，Win11 DWM 原生圆角无边框外壳 + 宿主进程看门狗，双击即开、关窗即退。 |

---

## 🛰️ 实测探测与真实开工实录

<div align="center">
  <img src="./assets/honest-probe.svg" alt="Real Usability Probe and Live Roundtable Dispatch" width="100%" />
</div>

<br />

<table>
  <tr>
    <td width="50%" valign="top">
      <h4>🪟 纯原生 Flutter Win11 无边框外壳 & 质感排版</h4>
      彻底去掉 WebView2，采用 Flutter Windows 原生 C++ Runner + <code>dwmapi.dll</code> 启用 Win11 圆角（<code>DWMWCP_ROUND</code>）与单层 42px 顶栏；采用一体式 Shell Card 外壳容器与 <b>Geist + Noto Sans SC</b> 6 阶严格字号体系。
    </td>
    <td width="50%" valign="top">
      <h4>🎭 AI 娘圆桌剧场 & 自由 DAG 编排</h4>
      内置 8 位 AI 拟人化角色立绘与 5 种实时情绪表情（发言聚光灯、消息飞行光弧、多轮圆桌绿灯表决、4 分类筛选与长发言折叠），并与自由流程图节点头像、独立多团队编排深度联动；顶栏支持一键切换「<b>AI娘剧场 / 极简模式</b>」。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h4>🧰 工程抽屉 & Diff 批注回发</h4>
      可拖拽右侧工程抽屉集成 <b>原始流 · 本地 PowerShell 终端 · Git Diff（支持写批注一键回发给 AI 修复）· Git Worktree 隔离沙箱 · <code>AGENTS.md</code> 实时编辑</b>，全屏 <code>Ctrl+K</code> 零延迟直达任意命令。
    </td>
    <td width="50%" valign="top">
      <h4>⚡ 零黑框原生双引擎架构</h4>
      纯原生 <code>Quorum.exe</code>（Flutter GPU 渲染）+ 零窗口 <code>quorum_engine.exe</code>（<code>tokio + axum + reqwest + notify</code>，<code>#windows_subsystem = "windows"</code> + Win32 父进程看门狗），无黑框弹窗、离线零依赖运行。
    </td>
  </tr>
</table>

---

## 🛠️ 一键构建纯原生 Windows 桌面端

```powershell
# 1. 克隆仓库
git clone https://github.com/ZhaoZan010903/Quorum.git
cd Quorum

# 2. 一键完成全量静态检查 + 自动化测试 + 编译原生 dist\Quorum.exe 与无头 dist\quorum_engine.exe
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

双击生成的 **`dist\Quorum.exe`** 即可启动纯原生桌面端（Windows 10 / 11 x64，无需 WebView2，无黑框弹窗）。

<details>
<summary><strong>💻 附带引擎命令行模式（点击展开：CLI 探测 / 无头 Web 服务 / Sidecar）</strong></summary>

```powershell
# 实时探测本机所有 AI CLI 的真实可用性、剩余订阅额度与官方插件（输出 JSON）
.\dist\quorum_engine.exe --probe

# 无头本地 API 服务模式
.\dist\quorum_engine.exe --serve --port 8765

# Sidecar 引擎模式（由 Quorum.exe 自动以零黑框 + 握手文件 + 父进程看门狗托管）
.\dist\quorum_engine.exe --sidecar --port 0
```

</details>

<details>
<summary><strong>🗂️ 仓库目录与技术架构一览（点击展开）</strong></summary>

```text
Quorum/
├── src/
│   ├── main.rs                  # 纯无头 Rust 引擎入口（--probe / --serve / --sidecar + Win32 父进程看门狗）
│   ├── server.rs                # Axum REST + WebSocket 服务
│   ├── model.rs                 # 统一领域模型（团队库、自由工作流节点、SavedWishWorkflow 模板库）
│   ├── discovery.rs             # CLI / HTTP API 真实可用性、额度与官方插件并发实测探针
│   ├── registry.rs              # 数据驱动的多模型 CLI / HTTP 配方注册表（零写死解耦）
│   ├── git.rs / worktree.rs     # Git Diff、文件实时监听、Worktree 隔离开发沙箱
│   ├── engine/
│   │   ├── wish_graph.rs        # 双模式引擎（并发首轮圆桌 / 绿灯表决 / Leader 终局拍板 / 回环 / 断点续跑）
│   │   ├── wish.rs              # 任务生命周期、蓝图解析、静态引用检查、代码落盘与提示词下发
│   │   └── ...                  # 圆桌、长链会话与引擎基础设施
│   └── runner/                  # CLI（流式 NDJSON 解析与插件透传）、HTTP SSE、工程 Shell 执行器
├── flutter_app/
│   ├── lib/                     # 纯原生 Flutter 3.50.2 UI（工作台 / 2.5D 圆桌剧场 / DAG 工作流 / 空间团队舞台）
│   ├── assets/aichan/           # 8 位 AI 拟人化立绘与 8 情绪高清半身表情差分透明 PNG（72 张）
│   ├── assets/fonts/            # Geist 英文字体（SIL OFL 1.1）
│   └── windows/runner/          # Win11 DWM 原生圆角无边框壳 + MethodChannel 窗口桥接
├── assets/                      # 矢量品牌标识与自定义 SVG 架构视觉图
└── build.ps1                    # 一键全检（Flutter + Clippy + Rust 单测）并构建 dist\ 原生包
```

</details>

---

## 🎨 致谢与素材许可声明

- **AI 拟人化角色立绘与表情素材**：源自开源素材集 [`lmy414/ai-chan-sheets`](https://github.com/lmy414/ai-chan-sheets)（角色原作主体为 **ZipZipPipe（胖次狐）**，二次整理采用 **CC BY-NC-SA 4.0** 非商业共享协议，仅用于非商业开源展示与交互体验，可在顶栏一键切换为无立绘「极简模式」）。
- **字体**：拉丁与数字排印采用 Vercel 开源字体 **Geist**（SIL Open Font License 1.1），中文优先搭配系统原生 **Noto Sans SC / Segoe UI Variable**，等宽代码采用 **Cascadia Code**。

---

<div align="center">
  <br />
  <img src="./assets/quorum-logo.svg" width="36" height="36" alt="Quorum" />
  <p>
    <strong>QUORUM · 共议</strong><br />
    <sub>Stop babysitting prompts. Put your AI models around one table and ship.</sub>
  </p>
</div>
