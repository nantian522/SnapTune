# SnapTune · 骁龙性能面板

[![Platform](https://img.shields.io/badge/platform-Qualcomm%20Snapdragon-blue)]()
[![Root](https://img.shields.io/badge/root-KernelSU%20%7C%20Magisk-green)]()
[![License](https://img.shields.io/badge/license-MIT-lightgrey)]()

> **⚠️ 仅限高通骁龙设备**  
> **⚠️ 可解除温度保护，可能导致硬件过热损坏**  
> **⚠️ 使用风险自负，详见文末免责声明**
> ***已在Xiaomi Pad 6S Pro亲测有效***
> **（你最好有一个***强劲的***散热器）**

基于 KernelSU / Magisk 的性能调校模块，偏重于GPU调教，但也提供帧率、CPU、温控的一体化 WebUI 控制面板，。

---

## 功能

### 帧率控制
- 全局切换 144Hz / 120Hz / 90Hz / 60Hz
- 按应用（per-uid）锁定帧率
- 自动识别当前刷新档位

### CPU 调校
- 三簇频率（小核 / 中核 / 大核）独立设置
- 四档预设：省电 / 均衡 / 性能 / 极速
- 调度器切换（schedutil / performance / walt 等）

### GPU 调校
- 频率范围设置（220 ~ 680 MHz）
- 自动识别当前档位

### 温控
- 一键禁用 / 恢复全部温控设备
- 自动排除背光（避免黑屏）
- GPU 温度实时显示

### 高级参数
- `perfmgr` 开关
- `max_freq_limit_level` 调整
- `thermal_pwrlevel` 手动设置

---

---

## 依赖

### 必需
- **KernelSU** 或 **Magisk**
- **高通骁龙设备**（msm / sm / kalama / taro 等平台）
- Android 12+

### 帧率功能额外需要
- **Scene**（`com.omarea.vtools`）

> 本模块**不包含** Scene 的任何文件。  
> 安装时会从你已安装的 Scene 中提取 `assets/toolkit/binder13.so`。  
> 未安装 Scene 时，CPU / GPU / 温控功能仍然可用，仅帧率功能不可用。

---

## 安装

1. 确保已安装 **Scene**（帧率功能需要）
2. 下载 `snaptune-vX.X.zip`
3. KernelSU / Magisk → 模块 → 从本地安装
4. 重启设备
5. 打开模块的 WebUI 查看状态

安装日志会显示 SoC 检测和 Scene 提取结果。

---

## 使用

### 帧率页
- 顶部显示当前刷新档位
- 「开启 144Hz」切换硬件到 144Hz
- 「给该应用设 144」按包名锁定帧率

### 性能页
- CPU / GPU 档位自动识别
- 四个预设按钮一键切换
- 手动输入频率精确控制

### 温控页
- 「禁用全部温控」解除所有降温限制
- 「恢复温控」重启温控服务

> **强烈建议配合散热器使用**

---

## 命令行监控

模块内置 `script/mon.sh`，安装后位于：

```
/data/adb/modules/fps144/script/mon.sh
```

Termux 和 Android shell 都能运行。

### 怎么运行

**方式一：Termux（推荐）**

```bash
sh ~/mon.sh
```

**方式二：不装 Termux**

```bash
su -c "sh /data/adb/modules/fps144/script/mon.sh"
```

**方式三：WebUI**

性能页底部 → 「命令行监控」→ 点「查看一次快照」，结果输出到运行日志。

### 参数

| 参数 | 说明 |
|---|---|
| （无） | 每秒刷新 |
| `0.5` | 指定刷新间隔（秒） |
| `--once` | 只输出一次 |
| `--no-color` | 禁用 ANSI 颜色 |

`Ctrl+C` 退出实时模式。

### 输出怎么看

```
SnapTune Monitor   18:49:06
档位  CPU 性能   GPU 极速
状态  火力全开 ON   温控 禁用   守护 运行中   HAL 停止
────────────────────────────────────────────────
核簇   当前     范围            调度器
CPU0-2   2.02G  [0.31~2.02]     performance
CPU3-6   1.29G  [0.50~2.80]     performance
CPU7     1.36G  [0.60~3.19]     performance
GPU       680M  [680~680]       msm-adreno-tz
────────────────────────────────────────────────
GPU 负载  48% ██████████░░░░░░░░░░░░
GPU 温度 78.4°C   温控档位 0   满频
CPU 温度 86.8°C   大核上限 3.19G
```

| 行 | 含义 |
|---|---|
| **档位** | CPU / GPU 当前档位：省电（蓝）、均衡（绿）、性能（紫）、极速（红） |
| **状态** | 火力全开开关、温控是否禁用、守护进程、热管理 HAL |
| **当前** | 该簇此刻的运行频率 |
| **范围** | `[最小~最大]` 配置区间；两者相等表示已锁频 |
| **GPU 负载** | `gpu_busy_percentage` 进度条 |
| **GPU 温度** | 结温，<70 绿 / 70–80 黄 / >80 红 |
| **温控档位** | `pwrlevel`，0 = 满频，>0 = 已降档 |
| **CPU 温度** | 所有 CPU 核心中的最高温度 |
| **大核上限** | 大核当前允许的最高频率 |
| **⚠ 温控压制中** | 大核上限低于 2.0G，说明正被温度限制 |

### 档位判定规则

**CPU**（看大核 min/max）：

```
max ≥ 2.6G 且 min ≥ 90% max  → 极速（已锁频）
max ≥ 2.6G                   → 性能
max ≥ 2.0G                   → 均衡
其它                          → 省电
```

**GPU**（看上限）：

```
≥ 680 MHz → 极速    ≥ 615 → 性能    ≥ 475 → 均衡    其它 → 省电
```

> 3.19 GHz 是 boost 频率，只能瞬时使用，不能作为常驻 min/max，
> 因此「极速」按 2.6G 以上 + 锁频判定。

> **关于剩余的 CPU 降频**：本插件已把用户端温控等限制关闭（mi_thermald、thermal HAL、perfmgr、cooling device），
> 若仍出现 CPU 降频，那属于内核层面（硬件 LMH / 内核 cpufreq 驱动的温度保护），用户态无法再解除。

## 原理简述

| 功能 | 实现 |
|---|---|
| 全局刷新率 | `SurfaceFlinger` 的 `activeMode` 切换 |
| per-app 帧率 | `IDisplayManager.setRefreshRateOverride(uid, rate)` |
| CPU 频率 | `/sys/devices/system/cpu/cpufreq/policy*/scaling_*` |
| GPU 频率 | `/sys/class/kgsl/kgsl-3d0/devfreq/` |
| 温控 | `/sys/class/thermal/cooling_device*/cur_state` |

帧率覆盖需要先开启：
```sh
setprop ro.surface_flinger.enable_frame_rate_override true
```
（模块的 `post-fs-data.sh` 会自动设置）

---

## 风险警告

**禁用温控后，GPU 温度可达 90°C+，长期使用会导致：**

- 电池加速老化（续航下降）
- 屏幕残影 / 亮度衰减
- 主板焊点疲劳（随机死机、花屏）

**建议：**
- 配合散热背夹使用
- 90°C 以上立即停止高负载
- 不要长时间挂机满频

---

## 卸载

1. KernelSU / Magisk → 模块 → 卸载
2. 重启设备

温控和频率设置会自动恢复默认。

---

## 作者

- **NanTian** — 项目发起、测试、需求设计
- **DeepSeek Harness (DSH)** — AI 辅助开发

> 本项目由 NanTian 与 AI 协作完成，版权归 NanTian 所有。

---

## 反馈

- **邮箱**：mc15192975561@163.com
- **Issues**：https://github.com/nantian522/SnapTune/issues

提交问题时请附上：机型、SoC 型号、Android 版本、复现步骤，以及相关日志：

```
/data/adb/modules/fps144/log.txt
/data/adb/modules/fps144/turbo.log
```

## License

[MIT](LICENSE)

---

## 免责声明

本模块仅供学习研究使用。

使用本模块可能导致设备过热、硬件损坏、数据丢失。作者不对任何直接或间接损失承担责任。

**刷机有风险，操作需谨慎。**
