# Task Board 本地部署说明

> [!IMPORTANT]
> **本文档适用于本地部署模式，不涉及远程服务器操作。**
> 所有步骤均在当前机器上执行，无需 SSH 连接、无需远程服务器配置。

**项目**: Task Board (任务看板)  
**技术栈**: Python 3.12 (FastAPI + Uvicorn) + 静态 HTML 前端  
**部署方式**: 本地 Git pull + 本地依赖安装 + 本地服务重启  
**访问地址**: `http://127.0.0.1:33333`  
**端口**: 33333  

---

## 1. 前置条件

### 1.1 本地环境要求

| 项目 | 要求 | 说明 |
|------|------|------|
| **Python** | ≥ 3.12 | 运行环境，脚本会检测版本 |
| **Git** | 已安装 | 拉取最新代码 (`git pull origin main`) |
| **uv** 或 **pip** | 至少一种可用 | 依赖管理（优先 uv，fallback 到 pip） |
| **systemd --user** | 可选 | 服务进程管理；未安装时脚本自动 fallback 到 nohup |
| **lsof** 或 **ss** | 至少一种可用 | 端口占用检测（优先 ss，fallback 到 lsof） |

### 1.2 技术架构

```
┌──────────────────────────────────────────┐
│           本地机器 (127.0.0.1)           │
│                                          │
│  Git repo → Python venv → Uvicorn        │
│                              :33333       │
│  systemd --user 管理进程                  │
│  (或 nohup fallback)                      │
└──────────────────────────────────────────┘
         ↓
  http://127.0.0.1:33333
  http://127.0.0.1:33333/api/health
  http://127.0.0.1:33333/api/docs
```

### 1.3 Git 仓库

- 本地仓库需在 `main` 分支
- 远程 origin 已配置（`git pull origin main` 需可用）
- 项目根目录包含 `backend/` 和 `frontend/` 目录

### 1.4 systemd 服务文件（可选）

如果使用 `systemd --user` 管理服务，需提前配置：

```bash
mkdir -p ~/.config/systemd/user/
cat > ~/.config/systemd/user/task-board.service << 'EOF'
[Unit]
Description=Task Board API (FastAPI)
After=network.target

[Service]
Type=simple
WorkingDirectory=%h/git/task-board
ExecStart=%h/git/task-board/.venv/bin/python -m uvicorn backend.main:app \
  --host 127.0.0.1 --port 33333
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable task-board
```

**如果未配置 systemd**，脚本会自动使用 `nohup` fallback 方式启动服务。

---

## 2. 使用方法

### 2.1 完整部署

```bash
cd /path/to/task-board
bash scripts/deploy-to-prod.sh
```

### 2.2 部署流程

```
┌─────────────────────────────────────────────────┐
│              scripts/deploy-to-prod.sh           │
├─────────────────────────────────────────────────┤
│  0. 部署前钩子 (Python 版本检测 + 本地测试)      │
│  1. 创建本地备份点 (tar.gz, 排除 .git/.venv)     │
│  2. 生成 VERSION 文件 (commit hash + 构建时间)   │
│  3. 本地 Git pull (拉取 origin/main)             │
│  4. 验证代码版本 (本地 commit hash 确认)          │
│  5. 安装 Python 依赖 (uv sync → pip fallback)    │
│  6. 关键文件验证 (12 个核心文件必须存在)          │
│  7. .env 配置备份 (如存在)                       │
│  8. 重启服务 (systemctl --user → nohup fallback) │
│  9. 健康检查 (端口监听 + HTTP API + 关键页面)    │
│  10. 部署后钩子 (数据库检查 + pycache 清理)      │
│  11. 输出部署报告                                │
└─────────────────────────────────────────────────┘
```

### 2.3 部署输出示例

```
========================================
⚠️  WARNING: LOCAL PRODUCTION DEPLOYMENT ⚠️
Service:   task-board
Port:      33333
Stack:     Python (FastAPI + Uvicorn)
Mode:      LOCAL (no remote server)
========================================
[STEP] 执行部署前钩子...
[INFO] 本地 Python 版本：3.12
[OK]   部署前钩子完成
[STEP] 创建部署备份点...
[OK]   备份已创建：/tmp/deploy-backups/task-board/code-20260426-194400.tar.gz
[STEP] 生成 VERSION 文件...
[OK]   VERSION 文件已生成
[STEP] 拉取最新代码...
[INFO] Already up to date.
[STEP] 验证代码版本...
[INFO] 本地 Commit: abc1234
[OK]   代码版本确认：abc1234
[STEP] 安装 Python 依赖...
[INFO] 使用 uv sync 安装依赖...
[OK]   依赖安装完成
[STEP] 验证关键文件...
[INFO]   ✅ backend/main.py
[INFO]   ✅ backend/config.py
  ... (共 12 个文件)
[OK]   关键文件验证通过
[STEP] 重启服务...
[INFO] systemd 重启成功
[OK]   服务重启完成
[STEP] 等待服务启动 (3 秒)...
[STEP] 执行健康检查...
[OK]   端口 33333 监听正常
[OK]   健康 API 响应正常
[OK]   页面正常：/
[OK]   页面正常：/api/health
[OK]   页面正常：/api/docs
[OK]   健康检查全部通过
========================================
✅ 本地部署完成！
Service:     task-board
Frontend:    http://127.0.0.1:33333
API Docs:    http://127.0.0.1:33333/api/docs
Health:      http://127.0.0.1:33333/api/health
Version:     abc1234
========================================
```

### 2.4 语法检查（不实际部署）

```bash
bash -n scripts/deploy-to-prod.sh    # 检查脚本语法
```

---

## 3. 配置项说明

所有配置在 `scripts/deploy-to-prod.sh` 头部定义：

```bash
# ========== 项目配置 ==========
SERVICE_NAME="task-board"           # 服务名称，用于 systemd 和备份标识
LOCAL_PORT=33333                     # 服务监听端口（127.0.0.1）
MAX_RETRIES=3                        # 健康检查最大重试次数
MAX_BACKUPS=10                       # 保留备份文件的最大数量

# Python 特定配置
PYTHON_VERSION="3.12"                # 要求的 Python 版本
VENV_DIR=".venv"                     # 虚拟环境目录
PYTHON_BIN="${VENV_DIR}/bin/python"  # Python 可执行文件路径
PIP_BIN="${VENV_DIR}/bin/pip"        # pip 可执行文件路径
```

### 3.1 配置项详细说明

| 配置项 | 必填 | 默认值 | 说明 |
|--------|------|--------|------|
| `SERVICE_NAME` | ✅ | `task-board` | 唯一服务标识，影响 systemd 服务名和备份目录名 |
| `LOCAL_PORT` | ✅ | `33333` | FastAPI/Uvicorn 监听端口（仅 127.0.0.1） |
| `MAX_RETRIES` | 否 | `3` | 健康检查重试次数（每次间隔 2 秒） |
| `MAX_BACKUPS` | 否 | `10` | 备份保留数量，超出自动清理旧备份 |
| `PYTHON_VERSION` | 否 | `3.12` | 用于版本提示展示 |
| `VENV_DIR` | 否 | `.venv` | Python 虚拟环境目录 |

### 3.2 关键文件清单

`REQUIRED_FILES` 数组定义了部署后必须存在的关键文件：

```bash
REQUIRED_FILES=(
  "backend/main.py"          # FastAPI 入口
  "backend/config.py"        # 配置模块
  "backend/models.py"        # 数据库模型
  "backend/database.py"      # 数据库连接
  "backend/schemas.py"       # Pydantic 模型
  "backend/routers/__init__.py"
  "backend/routers/projects.py"   # 项目管理路由
  "backend/routers/tasks.py"      # 任务管理路由
  "backend/routers/statuses.py"   # 状态管理路由
  "pyproject.toml"           # 项目依赖定义
  "${VENV_DIR}/bin/python"   # Python 虚拟环境
  "frontend/index.html"      # 前端页面
)
```

如果任何文件缺失，部署将失败并自动回滚。

### 3.3 健康检查路径

`CHECK_PATHS` 数组定义健康检查的目标端点：

```bash
CHECK_PATHS=(
  "/"              # 前端首页
  "/api/health"    # 健康检查 API
  "/api/docs"      # Swagger API 文档
)
```

---

## 4. 故障排查指南

### 4.1 端口被占用

**症状**:
```bash
[ERROR] 端口 33333 未监听
```

**解决方案**:
```bash
# 检查占用端口的进程
lsof -i :33333
# 或
ss -tlnp | grep 33333

# 手动释放端口
lsof -ti:33333 | xargs kill -9
```

### 4.2 Python 版本不符

**症状**:
```bash
[WARN] 无法检测本地 Python 版本
```

**解决方案**:
```bash
# 检查 Python 版本
python3 --version

# 如果版本低于 3.12，需要升级
# Ubuntu/Debian:
sudo apt install python3.12 python3.12-venv
# 或使用 pyenv:
pyenv install 3.12
pyenv global 3.12
```

### 4.3 uv 未安装 / 依赖安装失败

**症状**:
```bash
[ERROR] uv sync 失败
```

**解决方案**:
```bash
# 安装 uv
curl -LsSf https://astral.sh/uv/install.sh | sh

# 或手动使用 pip
cd /path/to/task-board
.venv/bin/pip install -e .

# 查看详细错误
.venv/bin/pip install -e . -v
```

### 4.4 systemd 服务启动失败

**症状**:
```bash
[ERROR] systemd 重启失败
```

**解决方案**:
```bash
# 检查服务状态
systemctl --user status task-board

# 查看日志
journalctl --user -u task-board -n 50

# 检查服务文件是否存在
cat ~/.config/systemd/user/task-board.service

# 重新加载服务配置
systemctl --user daemon-reload

# 手动启动（如果 systemd 无法使用）
# 脚本会自动 fallback 到 nohup 方式
```

### 4.5 健康检查失败

**症状**:
```bash
[ERROR] 健康 API 检查失败（3 次尝试）
```

**解决方案**:
```bash
# 1. 确认服务是否运行
systemctl --user status task-board
# 或
lsof -i :33333

# 2. 手动测试 API
curl -v http://127.0.0.1:33333/api/health

# 3. 查看应用日志
cat /tmp/task-board.log    # nohup 方式时的日志
journalctl --user -u task-board -n 100  # systemd 方式时的日志

# 4. 手动启动排查
cd /path/to/task-board
.venv/bin/python -m uvicorn backend.main:app --host 127.0.0.1 --port 33333
```

### 4.6 关键文件缺失

**症状**:
```bash
[ERROR] 关键文件缺失：backend/main.py
[ERROR] 部署验证失败，启动自动回滚...
```

**解决方案**:
1. 脚本会**自动回滚**到上一个备份版本
2. 检查文件是否存在：
   ```bash
   ls -la backend/main.py backend/config.py
   ```
3. 检查 Git 状态：
   ```bash
   git status
   git diff
   ```
4. 如果文件确实被误删：`git checkout -- <file>`

### 4.7 Git Pull 失败

**症状**:
```bash
[WARN] Git pull 失败（可能无远程更新或网络问题），继续...
```

**解决方案**:
- 这是**正常现象**，脚本会在 Git pull 失败后继续执行（本地代码可能已是最新）
- 如有新代码未拉取，检查远程配置：
  ```bash
  git remote -v
  git fetch origin
  git status
  ```

### 4.8 自动回滚

当部署过程中出现严重错误时，脚本会自动回滚：

1. 停止当前服务
2. 从最新备份恢复代码（`/tmp/deploy-backups/task-board/code-*.tar.gz`）
3. 重新安装依赖
4. 重启服务
5. 验证回滚后服务是否恢复正常

**如果自动回滚也失败**:
```bash
# 查看备份目录
ls -lt /tmp/deploy-backups/task-board/

# 手动恢复
latest=$(ls -t /tmp/deploy-backups/task-board/code-*.tar.gz 2>/dev/null | head -1)
tar -xzf $latest -C $(dirname /path/to/task-board)

# 重新安装依赖并启动
cd /path/to/task-board
uv sync
systemctl --user restart task-board
# 或 nohup 方式:
nohup .venv/bin/python -m uvicorn backend.main:app --host 127.0.0.1 --port 33333 &
```

### 4.9 数据库文件异常

**部署后钩子会检查**：
```bash
# 部署脚本会自动检查 .db 文件是否存在
find /path/to/task-board -name '*.db' -type f
```
- 首次部署时无数据库文件是**正常的**
- 如果运行中的部署报数据库异常，检查 `backend/database.py` 配置

---

## 5. 附录

### 5.1 备份管理

所有备份存储在本地 `/tmp/deploy-backups/task-board/`：

```bash
# 查看所有备份
ls -lt /tmp/deploy-backups/task-board/

# 手动清理旧备份（脚本会自动保留最近 10 个）
rm /tmp/deploy-backups/task-board/code-*.tar.gz   # 谨慎操作！
```

### 5.2 .env 配置保护

部署脚本会在部署前自动备份 `.env` 文件（如果存在）：
- 备份文件名格式：`.env.bak.YYYYMMDD-HHMMSS`
- 备份位于项目根目录

**注意**: `.env` 已被 `.gitignore` 排除，不会被 Git 覆盖。

### 5.3 服务管理常用命令

```bash
# 查看服务状态
systemctl --user status task-board

# 重启服务
systemctl --user restart task-board

# 停止服务
systemctl --user stop task-board

# 查看服务日志
journalctl --user -u task-board -f

# nohup 方式查看日志
tail -f /tmp/task-board.log

# 查看端口占用
lsof -i :33333
ss -tlnp | grep 33333
```

### 5.4 相关文档

| 文档 | 位置 | 说明 |
|------|------|------|
| 部署脚本源码 | `scripts/deploy-to-prod.sh` | 本地部署脚本，v2.0 |
| VERSION 文件 | `VERSION` | 每次部署自动生成 |

---

**维护者**: CTO  
**版本**: v2.0  
**最后更新**: 2026-04-26  
**部署模式**: 本地部署（无远程服务器操作）
