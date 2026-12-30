[简体中文](README.md) | [English](README_EN.md)

# Tumio（图苗）v0.5.0

> **系统要求**
>
> - 本项目使用基于 MLX 的本地模型，目前**仅支持 macOS 15 及以上**，需要 **Apple Silicon（M1 及以上）**。
> - 内存 **24GB 起步**（4-bit 模型的最低要求），**推荐 32GB 及以上**；8-bit 模型需 32GB 起，48GB 更从容。

本地 Qwen-Image / FLUX 3 图片生成 macOS 应用，SwiftUI 前端 + Python/MFLUX 后端。

本仓库只包含源码、构建脚本和文档，不包含模型权重。

## 主要功能

- 启动时扫描已安装的本地模型；没有可用模型时弹出首次安装引导。
- 首次安装先检查 Apple Silicon、统一内存、磁盘和 Python / MLX / MFLUX 运行环境；环境准备好后再选择并下载模型。
- **模型中心**：已安装/可下载模型列表、设为默认、下载安装进度、取消/续传、删除 App 管理的模型。
- **模型更新检查**：只检查默认模型的上游提交和同系列新版本；兼容更新可下载并替换，新架构仅提示。
- **应用自动更新**：启动及运行期间定时检查 GitHub Releases（每天最多 3 次）；发现新版本后在设置按钮旁显示“发现新版本”和“更新”，点击下载、校验并重启升级。
- **系统检查**：Apple 芯片、CPU/GPU 核数、统一内存、macOS 版本、架构、Metal、磁盘余量、Python/MLX/MFLUX 状态，以及本机推荐模型。
- **默认模型保护**：默认模型不可用时自动回退到另一个已安装可用模型并提示。
- 0–6 张参考图；0 张文生图，1–6 张参考图编辑，顺序会影响结果。
- 参考图编辑的提示词自动优化只使用 Qwen-Image-2.1 内置的视觉编码器，不需要也不提供额外的优化器模型下载。FLUX 3 使用完整场景描述，不执行这条 Qwen 专用审查。
- 提示词采用「录入 / 导入文件」单选：选定一种后另一种锁定并变灰；点“重新选择”可切换。录入可编辑，导入文件只读。
- 生成时显示阶段/去散步数进度和简单日志；完成后在右侧结果区预览，可打开 Finder。
- 生成完成后在结果图下方显示本次耗时、MLX 峰值内存、CPU 平均核数与 CPU 时间、GPU 平均/峰值利用率，以及步数、分辨率和模型。
- 左侧工作区与右侧结果预览等宽、等高。
- 默认输出到 `~/Pictures/Tumio/`。

## 模型目录

模型目录包含当前 App 已适配的 Qwen-Image-2.1 系列和 FLUX 3 Image Klein 系列：

| 模型 | 量化 | 大小（约） | 说明 |
|---|---|---:|---|
| Qwen-Image-2.1 · ChatR Omni 4-bit | 4-bit | 11.98GB | 基于 Qwen-Image-2.1 的社区无审查微调；4/8/35 步；支持参考图编辑 |
| Qwen-Image-2.1 Turbo 4-bit | 4-bit | 9.96GB | 官方 8 步蒸馏版；标准权重 |
| Qwen-Image-2.1 Turbo 8-bit | 8-bit | 17.79GB | 更高精度；32GB 机器标为“可选，需实测”，不自动推荐 |
| FLUX 3 Image Klein 4-bit | 4-bit | 5.33GB | Black Forest Labs 5.6B 文生图/参考图编辑；16 步；参考图编辑；MFLUX 社区预量化 |
| FLUX 3 Image Klein 8-bit | 8-bit | 9.92GB | 更高精度；32GB 机器建议先实测，48GB 更从容 |

默认推荐 **Qwen-Image-2.1 · ChatR Omni 4-bit**。它是 Qwen-Image-2.1 的社区无审查 Omni 微调，不是官方原版；官方原版 Turbo 可从下方列表下载。32GB 机器上 8-bit 不自动推荐。

### FLUX 3 Image Klein

- 5.6B 参数，支持文生图、单参考图编辑和多参考图合成（模型最多 10 张；App 当前 UI 上限是 6 张）。
- 使用 MFLUX 社区预量化仓库：4-bit 约 5.33GB，8-bit 约 9.92GB。仓库非官方转换，原模型的 FLUX Kommunity License 仍适用；官方源仓库是 gated，社区量化仓库可直接下载。
- 使用 **16 步**、蒸馏模型不需要 guidance 或负向提示词；宽高必须是 16 的倍数（当前 App 的输出比例都满足）。
- 提示词风格是**完整场景描述**（人物、服装、姿势、背景、镜头、光线），不是 Qwen 的 `<image1>` 标签。App 会在界面切换说明；当前 FLUX 3 不会执行 Qwen 专用的“参考图提示词自动优化”，此开关仅对 Qwen 模型生效。
- 速度差距很大：MFLUX 文档在 M4 Pro 64GB 上实测 q4、1024²、16 步约 105 秒；本机 **M1 Max 32GB** 实测 q4、512×768、16 步、3 张参考图约 **785 秒（约 13 分钟）**，峰值 9.48GB。32GB 机器会把 FLUX 3 标为“可选，需实测”，朋友的 M4 48GB 更从容。可以在高级设置里试 `float16 计算`，M1 系列可能有帮助。

### FLUX 3 无审查版本调查

截至 2026-12-28，没有找到**完整图像模型**的无审查 FLUX 3 Image Klein（DiT 主体仍是官方权重）。社区里带 “Uncensored” 的主要是：

- [AtomicChat/FLUX-3-Image-Klein-TE-Uncensored-GGUF](https://huggingface.co/AtomicChat/FLUX-3-Image-Klein-TE-Uncensored-GGUF)：只改 Qwen3-VL-4B 文本编码器的 refusal 方向，GGUF；官方说明这不改变图像安全过滤，因为开放图像模型本身没有过滤器。
- [AtomicChat/FLUX-3-Image-Klein-pup-Uncensored-GGUF](https://huggingface.co/AtomicChat/FLUX-3-Image-Klein-pup-Uncensored-GGUF)：只改 9B 提示词放大器（prompt upsampler），GGUF。
- [webmp3/Sakura-FLUX.3-Image-Klein-TextEncoder-Uncensored-GGUF](https://huggingface.co/webmp3/Sakura-FLUX.3-Image-Klein-TextEncoder-Uncensored-GGUF)：另一份只改文本编码器的版本。

这些是 GGUF / llama.cpp 路线，且不是完整图像模型；当前 App 使用 MFLUX 的 MLX q4/q8 权重加载路线，无法直接换用，所以**没有加入模型选择列表**。另外，FLUX Kommunity License 禁止绕过 BFL 的保护措施；部署前需自行确认许可。

## 模型更新检查

“设置 → 模型”顶部的“模型更新”只检查**当前默认模型**，不会批量检查其他已安装模型。检查来源为 Hugging Face、ModelScope、Civitai；当前模型的权重和 LoRA 来自 Hugging Face，同系列官方新版本会同时查询三个站点。

- **当前模型更新**：比较默认模型上游仓库（例如 ChatR Omni 的主模型和 Turbo LoRA）的最新提交，并查找同一微调模型的新仓库/新版本。确认后点击“下载并替换”，App 会先下载到暂存目录，检查通过后替换 App 管理的模型；下载期间暂不能生成图片。替换失败会保留原模型。当前模型来自 `chatr_mlx` 时，新版本会安装到 App 模型目录并优先使用，旧缓存不删除。
- **同系列新版本**：还会检查官方发布的更高版本，例如 Qwen-Image 系列的新一代模型（如 Qwen-Image-3）或 FLUX 新版本。这类全新版本目前只提示并附模型页面链接，不会直接覆盖现有模型；因为它可能使用新的运行时架构，需要等兼容当前运行时的 MFLUX 版本和 Tumio 适配后才能下载替换，避免替换后无法加载。
- 更新结果只保存在本次界面状态中；每次点击“检查更新”都会重新联网查询。检查本身只读取公开元数据，不下载模型权重。

![模型更新检查](docs/tumio-model-updates-v040.png)

## 应用自动更新

从 v0.5.0 开始，Tumio 通过 GitHub Releases 检查并安装自身更新：

- 启动约 3 秒后检查一次；应用运行期间每 4 小时再检查一次。
- 启动检查与运行中的定时检查合计，每个自然日最多联网检查 3 次；计数保存在用户偏好中，超过后当天不再请求。
- 查询 `https://api.github.com/repos/zeeler/tumio/releases`，在稳定版（非 draft、非 prerelease）中选择高于当前版本的最高版本。Tag 使用 `vX.Y.Z`。
- 有新版本时，在主界面右上角设置按钮旁显示“发现新版本 vX.Y.Z”和“更新”按钮，不使用打断式弹窗。
- 点击“更新”后下载对应 `Tumio-X.Y.Z.zip`，校验 SHA-256（`Tumio-X.Y.Z.zip.sha256` 或 GitHub asset digest）、Bundle ID、版本号、最低 macOS 版本和 `codesign --verify --deep --strict`；校验通过后由独立的更新助手等待 App 退出，替换当前 `Tumio.app` 并自动重新打开。替换失败会恢复旧版本。
- 正在生成图片、下载或更新模型、准备运行环境时不会安装更新，点击“更新”会提示稍后再试。下载和安装更新期间也不能开始新的生成或模型操作。
- 如果 App 位于只读位置（例如 Gatekeeper 的 App Translocation 目录），会提示先把 `Tumio.app` 移到 `Applications` 等可写目录。

**v0.4.0 及更早版本没有内置更新器，需要先手动安装一次 v0.5.0**；之后的新版本才可以通过 App 内“更新”自动安装。

当前包使用 ad-hoc 签名。更新包来自 GitHub Release，并校验发布资产中的 SHA-256 和代码签名完整性；这能防止下载损坏。面向更广用户长期分发时，建议使用稳定的 Developer ID 签名和公证，或引入 Sparkle 的 EdDSA 更新签名来加强发布链校验。

### 发布新版本

`scripts/release.sh` 会构建 App、生成 ZIP 与 `.sha256`、创建并推送 `vX.Y.Z` 标签，并使用已登录的 GitHub CLI 创建 Release（上传 ZIP 和校验文件）：

```bash
# 先提交版本号和 README 变更并推送到 main
RELEASE_NOTES_FILE=/path/to/notes.md ./scripts/release.sh
```

## 模型存放

- 现有的 `chatr_mlx/hf_cache` 中 Qwen-Image-2.1 · ChatR Omni 4-bit + LoRA 会原地识别为已安装，不复制、不重新下载。
- 新下载的模型位于 `~/Library/Application Support/Tumio/Models/`。
- 默认模型记录在用户偏好中；模型扫描结果和下载任务位于 App Support 的 `Tumio/` 目录。
- 下载通过本机 `huggingface_hub` 完成；默认“自动测速”，每次下载前测试 Hugging Face 官方、hf-mirror.com 和 hf-mirror.net 的可用性与速度，优先使用最快的源，失败自动切换。
- 只有点击“下载并安装”后才开始下载；生成图片时不需要网络。
- 可在“设置 → 通用 → 下载源”手动锁定 Hugging Face 官方、hf-mirror.com、hf-mirror.net 或自定义镜像。

### 国内下载源

官方 Hugging Face 在国内网络下可能不可达或较慢；ModelScope 有官方 Qwen-Image-2.1/Turbo 镜像，但目前没有找到本 App 使用的 ChatR Omni 和 mflux-community 量化仓库，因此不把它作为这些模型的下载源。当前策略是：

- 自动测速不预设“国内一定最快”：你的网络哪个源实测最快就用哪个。
- 官方和两个社区镜像互为备选，下载失败会自动按测速顺序重试下一个。
- 社区镜像（hf-mirror.com / hf-mirror.net）不是 Hugging Face 官方服务；下载源可以在设置中手动改回官方或填写自定义地址。
- 使用镜像时关闭 Xet，避免部分镜像不代理 Xet 对象存储而导致的下载失败。

## 启动与系统检查

- 启动做轻量模型扫描；默认模型缺失或损坏但有其他已安装模型时会自动回退并提示。
- 无模型时显示首次安装引导（不会自动下载）。
- 启动和打开系统检查时会检测 Python/MLX/MFLUX；第一次可能要求访问 Documents 文件夹。
- 设置分为三个页签：**模型 / 系统检查 / 通用**。

## 生成结果指标

结果图下方会显示：

- **总耗时**（秒，包含模型加载和保存），并列出生成和加载分别耗时；
- **峰值内存**：MLX 分配到的统一内存峰值（不是整机剩余内存）；
- **CPU 平均**：本次后端进程的 CPU 时间 / 总耗时，单位为等效 CPU 核数；同时显示 CPU 时间；
- **GPU 利用率**：生成期间每 0.5 秒从 `IOAccelerator PerformanceStatistics` 读取一次全机 GPU 利用率，显示平均值和峰值；它包含同一时间系统的显示/其他 GPU 负载，因此标注为“全机”；
- 本次的步数、生成分辨率和模型名。

这些数据仅保存在本次界面状态中，不写文件、不联网。

### 姿势优先级与包/配饰重排

当服装平铺图与姿势参考图的左右位置冲突时，按以下优先级处理：

1. **姿势参考图优先**：决定站姿、腿、手臂以及哪只手叉腰/自然下垂；不要镜像，也不要为了包改变姿势。
2. **服装图只决定单品外观**：衣服、鞋袜、包、墨镜的款式/材质/颜色来自 `<image2>`；平铺图中包放在左边不代表成品中也要放左边。
3. **包和配饰跟随姿势调整**：如果平铺图的包位于叉腰手同侧，就把包改放到另一侧肩膀或另一只空着的手上，并在提示词中写清楚最终位置。
4. **左右手标注用画面视角**：使用“画面左侧的手/画面右侧的手”或“与姿势参考图同侧”，避免“解剖学左手/右手”造成镜像；不确定时直接写“完全按照姿势参考图，不要镜像”。

内置视觉编码器在加入上述规则后的实测输出已明确写出“画面左侧的手叉腰，画面右侧的手自然下垂，小挎包应放置于画面右侧的手上”，不再沿用服装平铺图的左侧位置。

端到端验证（3 张参考图、512×512、4 步）：提示词审查约 43 秒，最终提示词写成“画面左侧的手叉腰，画面右侧的手自然下垂，小挎包应放置于画面右侧的手上”，生成图也按这个姿势出图。

## 参考图提示词审查与自动优化

仅 **Qwen-Image-2.1 系列**的参考图编辑（1–6 张参考图），并且“参考图提示词自动优化”开启时（默认开启，位于高级设置）：

1. 加载 Qwen 生图模型后，用其自带的 Qwen3-VL 视觉编码器查看每张参考图；
2. 判断提示词是否缺少姿势、表情、着装、位置、背景等对编辑结果有影响的细节，或者没有按模型约定用 `<image1>`、`<image2>`… 指代多张参考图；
3. 如果已经足够，直接使用原提示词；如果不够，改写成一段带图片索引的详细指令；
4. 改写结果必须覆盖所有参考图标签；如果模型漏掉参考图，就不采用这次改写，避免丢失参考内容；
5. 然后才用这个提示词开始生图。输入框里的原提示词不会被改写；结果面板会显示“提示词已根据参考图自动优化”，点开可以看实际使用的提示词和模型判断原因。

这一步只用本机已加载的模型，不联网。它会额外花约 30–45 秒（视参考图数量和模型而定）。也可以在高级设置中关闭“参考图提示词自动优化”。**FLUX 3 Image Klein 不执行此流程**：它的文本编码器没有生成头，提示词由用户写成完整场景描述。

官方的多图编辑约定是使用 `<image1>`、`<image2>` 这样的标签，而不是“图1”“参考图1”，这也是本次加入检查的原因之一。

### 配饰遮挡与参考图冲突

当不同参考图的属性落在同一部位时，按该部位的来源处理，而不是把配饰删掉：例如 `<image2>` 的穿着单品图里有一副太阳镜，那么它属于 `<image2>` 的配饰，应自然地戴在脸上并覆盖眼部；`<image1>` 的脸部身份只在未被遮挡的区域保留，不要求露出被墨镜遮住的眼睛，也不会把墨镜放头顶、悬浮或移走。帽子、首饰、包等配饰同样按实际佩戴/使用方式处理。提示词审查会在改写时把这类关系明确写出来。

## 分享给朋友（首次使用）

压缩包只包含 App 和脚本，不包含模型，也不依赖原开发者的 `chatr_mlx` 路径。朋友需要：

- Apple Silicon（M1 及以上）Mac，macOS 15+；内存 24GB 起步，推荐 32GB 及以上（8-bit 模型需 32GB 起）；
- 系统里有 **arm64 原生 Python 3.11+**（推荐 3.12 / 3.13），且能联网安装 Python 包；
- 至少约 4GB 空闲磁盘用于运行环境，另需约 12GB 下载 ChatR Omni 4-bit。

首次启动会依次出现：

1. 本机检查：芯片、CPU/GPU 核数、内存、macOS、磁盘；Intel Mac 会显示不支持。
2. 若没有可用运行环境：选择检测到的 Python 3.11+ 解释器，点击“准备运行环境”。App 会在 `~/Library/Application Support/Tumio/Engine/venv` 创建独立虚拟环境并安装 `mflux==0.24.0`；不会改动系统 Python。
3. 环境就绪后显示模型列表：推荐 **Qwen-Image-2.1 · ChatR Omni 4-bit**，也可选官方 Turbo 4-bit / 8-bit 和 FLUX 3 Image Klein 4-bit / 8-bit。
4. 点击“下载并安装”后才开始下载模型；完成后关闭引导，进入正常使用。

已有 `chatr_mlx` 环境的开发机仍会原地识别原模型和虚拟环境，不会改变旧安装。新安装使用 App 自己的 Engine 和 Models 目录。

如果通过聊天工具/网盘下载后 macOS 提示无法验证开发者，可右键 App 选择“打开”；这是 ad-hoc 签名、未做开发者公证造成的 Gatekeeper 提示。

## 首次生成时的 macOS 权限请求

旧安装的模型和 Python 环境位于 `~/Documents/.../chatr_mlx`，macOS 的隐私保护会要求一次访问“Documents”文件夹的授权。第一次生成或系统检查弹出对话框时请选择“允许”。如果误点了“不允许”，可以到“系统设置 → 隐私与安全性 → 文件与文件夹”里重新给 Tumio 打开 Documents 权限。新安装使用 Application Support，不需要访问 Documents。

## 构建

源码构建需要 Xcode 26+（开发环境使用 Xcode 27.3）；如果要在原开发机上继续使用旧的 `chatr_mlx`，保留该目录即可：

```bash
cd /path/to/tumio
./scripts/build_app.sh
open dist/Tumio.app
```

当前构建未启用 App Sandbox，使用 ad-hoc 签名；生成图片完全离线，首次准备运行环境和下载模型时需要联网。

默认路径：

- 新安装运行环境：`~/Library/Application Support/Tumio/Engine/venv/bin/python`
- 旧开发环境的兼容检测：`~/Documents/.../chatr_mlx`

可在 App 右上角齿轮设置中修改。后端脚本 `tumio_backend.py` 和 `tumio_model_manager.py` 已随 App 打包。

## 文件

- `Sources/Tumio/ContentView.swift`：主界面
- `Sources/Tumio/ModelCatalog.swift`：模型目录、安装校验和 App 管理的模型存储
- `Sources/Tumio/AppUpdateSupport.swift`：GitHub Release 检查、版本比较、每日次数限制、校验和安全替换
- `Sources/Tumio/ModelUpdateSupport.swift`：模型更新数据、安装记录和安全替换
- `Sources/Tumio/ModelUpdateViews.swift`：设置中的模型更新界面
- `Sources/Tumio/SystemProbe.swift`：macOS 软硬件与 Python/MFLUX 检测
- `Sources/Tumio/PythonEnvironment.swift`：Python 候选发现、独立运行环境安装
- `Sources/Tumio/ModelCenterViews.swift`：模型列表、系统检查、首次安装引导
- `Sources/Tumio/AppModel.swift`：进程调用、进度/日志解析、模型状态和下载
- `Sources/Tumio/SettingsView.swift`：设置三页签
- `Backend/tumio_backend.py`：按模型、步数和 LoRA 配置加载并生成
- `Backend/tumio_model_manager.py`：Hugging Face 模型下载
- `Backend/tumio_model_updates.py`：默认模型的多站更新检查
- `Backend/tumio_prompt_audit.py`：Qwen 参考图提示词审查指令与结果解析
- `scripts/make_icon.py`：logo 和 App Icon
- `scripts/release.sh`：构建、打包、打标签并创建 GitHub Release

## 许可证

本项目采用 [Apache License 2.0](LICENSE)。
