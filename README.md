<div align="center">
  <br />
  <img src="./assets/quorum-logo.svg" width="84" height="84" alt="Quorum Logo" />
  <h1>Q U O R U M · 共 议</h1>
  <p><strong>别再当 AI 之间的复制粘贴搬运工。<br />说一句话，把整支多模型工程团队叫到同一张桌子上。</strong></p>

  <p>
    <img src="https://img.shields.io/badge/Rust-Engine%20%2B%20Win11%20DWM-111827?style=flat-square&logo=rust&logoColor=white" alt="Rust" />
    <img src="https://img.shields.io/badge/Flutter-3.50%20Desktop%20UI-0f766e?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Packaging-Single%20Quorum.exe-14b8a6?style=flat-square" alt="Single Binary" />
    <img src="https://img.shields.io/badge/Tests-19%20Rust%20%2B%205%20Flutter%20Passing-16a34a?style=flat-square" alt="Tests" />
  </p>
</div>

---

## 为什么造 Quorum？

如果你同时装着 **Antigravity (`agy`)、Codex、Claude Code、Hermes、Gemini CLI** 或一堆云端 / 本地模型 API，大概每天都在重复这套荒诞流程：

1. 在 A 窗口里让一个模型出架构，复制它的方案；
2. 切到 B 窗口里贴给另一个模型写界面，再拷回 C 窗口让第三个模型接逻辑；
3. 跑崩了自己看报错、复制堆栈、来回救火；
4. 好不容易装了一个新 Agent CLI，软件给你亮着绿灯，一发任务才发现压根没配密钥或订阅早过期了。

**Quorum（共议）不想做第 101 个单模型聊天框。**  
它的目标只有一个——**一句话许愿式协同编程**：

> **自己派活 · 自己定目标 · 自己开圆桌 · 自己写提示词 · 自己并行干活 · 自己验收回环 · 只交付最终成品。**

---

## 核心哲学：双模式协同工作流

Quorum 把所有复杂编排收纳在「设置中心」，把日常主界面留给**一个干净的一句话输入框**，并在底层提供两种截然不同但同样强大的协作模式：

```mermaid
flowchart LR
    U["一句话需求"] --> M{"协作模式"}
    M -->|"模式一（默认）<br/>Leader 自主规划"| L0["Phase 0: Leader 评估成员能力<br/>动态生成工作流并实时展示"]
    M -->|"模式二<br/>用户自建工作流库"| S0["加载已保存的自定义工作流<br/>（支持保存多套命名模板）"]
    L0 --> RT["圆桌共议节点<br/>观点交锋 → 技术选型 → 原型设计"]
    S0 --> RT
    RT -. "可选：暂停给用户审阅" .-> LP["Leader 整理共识 & 拆解蓝图<br/>亲手为每个 Worker 编写专属提示词"]
    LP --> DEV["并行模块开发 / 同节点多人接力协作<br/>（同成员可跨多节点，同节点可多人合作）"]
    DEV --> QA["质量检验门<br/>静态引用检查 + 构建命令 + AI 评分"]
    QA -- "未达标：按策略打回归属人 / 指定角色 / 回跳节点" --> DEV
    QA -- "通过" --> OUT["交付成品目录 + 一键预览 + 增量迭代"]
```

### 模式一 · Leader 自主规划流程（默认）
你只需要选定团队与 **1 位 Leader**，直接说一句：*「帮我做一款高颜值桌面感音乐软件」*。
- **动态排兵布阵**：Leader 实时盘点团队成员的模型与专长边界，自主划定本任务专属的节点流程，并第一时间推送到工作台上方展示编排方案与依据。
- **圆桌共议内嵌进流程**：圆桌不再是孤立聊天室，而是工作流里的可配置一环——多 Agent 围绕「产品观点 → 技术选型 → 原型设计」自由交锋直至共识，支持勾选**「圆桌结束后暂停给我看」**，也可一键切换**「全自动只交成果」**。
- **Leader 亲手撰写 Worker 提示词**：Leader 整理圆桌定案后，不只分派模块标题，而是为每个 Worker / 节点撰写专属的 `workerPrompt`；你既可以直接透视、在线修改提示词，也可以随时改派负责人。
- **断点续跑**：如果中途因网络或额度中断，点击「**从断点重试**」自动跳过已通过节点，直接从失败节点恢复执行。

### 模式二 · 用户自建并保存多套工作流库
想把团队固定成你自己的研发流水线？在「设置 → 工作流编排与模板库」里：
- 自由增删、排序、启停 6 类节点：`圆桌共议`、`Leader 拆解派工`、`并行模块开发`、`专员/多人协作`、`质量检验与回环`、`人工审阅闸门`。
- 单个 `专员/多人协作` 节点支持**多选多名成员同节点接力协作**，并支持自定义节点提示词（留空则由 Leader 自动结合上游上下文生成）。
- 支持**另存为多套命名工作流**、原地更新与删除，回到工作台在「流程」下拉菜单一键切换。

---

## 克制但偏执的工程细节

| 维度 | Quorum 怎么做的 |
| :--- | :--- |
| **Win11 原生一体化外观** | `tao` + `wry` 无边框窗口动态调用 `dwmapi.dll`，原生 Win11 圆角（`DWMWCP_ROUND`）、柔和投影、深浅色同步，40px 单层顶栏支持拖动、双击最大化与 `─ □ ×` 原生比例控制键，彻底消除双层标题栏。 |
| **一体化单包交付** | Rust 调度引擎 + WebView2 桌面壳 + `rust-embed` 内嵌离线 Flutter 前端，编译直接产出单个 `dist/Quorum.exe`（~23.4 MB），告别 `quorum_engine.exe` 双包与外部 `web/` 目录。 |
| **CLI 与 API 严格分治** | **本地 Agent CLI**（读写文件、跑构建测试、透传本机官方插件/MCP）与 **模型 HTTP API**（OpenAI / Anthropic / DeepSeek / Ollama 纯推理）彻底分开管理；PowerShell 绝不冒充大模型，只在右侧工程抽屉里工作。 |
| **拒绝虚假在线探测** | 不只检查 `PATH` 有没有命令，而是实测真实登录态、密钥、剩余额度与官方插件：例如实测 `agy usage` 实时 5h/周额度与插件、解析 `hermes status` 精准识别未配置密钥并给出 `hermes setup` 修复命令、如实报告 Codex 异常状态。 |
| **模型与思考强度解耦** | 自动把 `model-high` / `model-xhigh` 这类混杂命名拆回「纯净模型 + 独立思考强度」，每位成员都能独立细粒度挑选官方插件与权限（只读 / 工作区写入）。 |
| **工程抽屉与交互手感** | 右侧可拖拽工程抽屉集成 **原始流 / 本地 PowerShell 终端 / Git Diff（支持批注一键回发工作流修复）/ Git Worktree 隔离沙箱 / `AGENTS.md` 编辑**；自研 `QuorumSelect` 弹出层默认折叠未安装配方，`Ctrl+K` 命令面板零延迟直达。 |

---

## 技术栈与项目结构

```text
.
├── src/
│   ├── main.rs                  # 单一入口：Win11 无边框 DWM 桌面壳 + --probe / --serve / --sidecar
│   ├── server.rs                # Axum REST + WebSocket 服务 + rust-embed 内嵌离线 Flutter 资源
│   ├── model.rs                 # 统一领域模型（团队、自由工作流节点、保存模板库、运行态）
│   ├── discovery.rs             # 本地 CLI / HTTP API 真实可用性、订阅额度与官方插件并发探测
│   ├── registry.rs              # 数据驱动的多模型 CLI / HTTP 配方表
│   ├── git.rs / worktree.rs     # Git Diff / 实时文件监听 / Worktree 隔离沙箱
│   ├── engine/
│   │   ├── wish_graph.rs        # 双模式工作流执行引擎（Phase 0 自主编排 / 圆桌 / 多人协作 / 回环 / 断点续跑）
│   │   ├── wish.rs              # 任务生命周期、蓝图解析、静态引用校验、代码落盘与提示词下发
│   │   └── ...                  # 圆桌、长链会话与工作流基础设施
│   └── runner/                  # CLI（流式 JSON 解析与官方插件透传）、HTTP SSE、工程 Shell 执行器
├── flutter_app/                 # Flutter 3.50.2 前端（工作台 / 5 页签设置中心 / 工程抽屉 / 命令面板）
├── assets/quorum-logo.svg       # Quorum 矢量品牌标识
├── embedded_web/                # 构建时自动同步的裁剪离线 Flutter 前端（编译进 Quorum.exe）
└── build.ps1                    # 一键全检（Flutter + Clippy + Rust 单测）并打包单一 Quorum.exe
```

---

## 快速构建与运行

### 环境要求
- **Windows 10 / 11 (x64)**（内置 Edge WebView2 Runtime）
- **Rust**（`stable-x86_64-pc-windows-gnu` 或 `msvc`）
- **Flutter SDK**（用于构建内嵌前端界面）
- 至少一个可用的本地 AI CLI（如 `agy`、`codex`、`claude`、`gemini`、`hermes` 等）或模型 HTTP API Key / 本地 Ollama

### 一键构建单包发布版

```powershell
# 全量静态检查 + 全部单测 + 编译前端并内嵌进单个 dist\Quorum.exe
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

构建完成后，双击 `dist\Quorum.exe` 即可启动桌面端。

### 附带命令行能力

```powershell
# 实时探测本机所有 AI CLI 的真实可用性、剩余额度与官方插件（输出 JSON）
.\dist\Quorum.exe --probe

# 无头本地 Web 服务模式（在浏览器中打开控制台）
.\dist\Quorum.exe --serve --port 8765

# Sidecar 引擎模式（供外部前端按 stdin 生命周期托管）
.\dist\Quorum.exe --sidecar --port 0
```

---

<div align="center">
  <sub>Built with Rust & Flutter · Designed for builders who want a real AI engineering team, not another chat box.</sub>
</div>
