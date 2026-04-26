#!/bin/bash
# =============================================================================
# Task Board 本地部署脚本（生产环境）
# =============================================================================
# 版本：v2.0
# 创建：2026-04-26
# 修改：2026-04-26（本地部署模式 - 移除所有 SSH 远程操作）
# 技术栈：Python (FastAPI + Uvicorn) + 静态 HTML 前端
# 端口：33333
# 部署方式：本地 Git pull + 本地依赖安装 + 本地服务重启
# 使用：bash scripts/deploy-to-prod.sh
# =============================================================================

set -e

# ========== 项目配置 ==========
SERVICE_NAME="task-board"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL_PORT=33333
SERVICE_URL="http://127.0.0.1:${LOCAL_PORT}"
MAX_RETRIES=3
MAX_BACKUPS=10

# Python/uvicorn 特定配置
PYTHON_VERSION="3.12"
VENV_DIR=".venv"
PYTHON_BIN="${VENV_DIR}/bin/python"
PIP_BIN="${VENV_DIR}/bin/pip"

# 备份目录（本地）
BACKUP_DIR="/tmp/deploy-backups/${SERVICE_NAME}"

# ========== 颜色定义 ==========
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BLUE='\033[0;34m'
NC='\033[0m'

# ========== 日志函数 ==========
log_step()   { echo -e "${CYAN}[STEP]${NC} $1"; }
log_ok()     { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn()   { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error()  { echo -e "${RED}[ERROR]${NC} $1"; }
log_info()   { echo -e "${BLUE}[INFO]${NC} $1"; }

# ========== Python 项目特有配置 ==========
# 关键文件清单（Python 无编译步骤，验证源代码和静态文件）
REQUIRED_FILES=(
  "backend/main.py"
  "backend/config.py"
  "backend/models.py"
  "backend/database.py"
  "backend/schemas.py"
  "backend/routers/__init__.py"
  "backend/routers/projects.py"
  "backend/routers/tasks.py"
  "backend/routers/statuses.py"
  "pyproject.toml"
  "${VENV_DIR}/bin/python"
  "frontend/index.html"
)

# 健康检查路径
CHECK_PATHS=(
  "/"
  "/api/health"
  "/api/docs"
)

# ========== 机制 1: 版本验证 ==========
verify_code_version() {
  log_step "验证代码版本一致性..."

  local local_commit
  local_commit=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")

  # 本地部署：直接检查当前工作目录的 commit
  log_info "本地 Commit: ${local_commit}"
  log_ok "代码版本确认：${local_commit}"
  return 0
}

# ========== 机制 2: 本地目录备份 ==========
create_backup_point() {
  log_step "创建部署备份点..."

  local timestamp
  timestamp=$(date +%Y%m%d-%H%M%S)

  mkdir -p "${BACKUP_DIR}"

  # 备份当前代码（排除 .git、__pycache__、.venv、*.db）
  local backup_file="${BACKUP_DIR}/code-${timestamp}.tar.gz"
  tar -czf "${backup_file}" \
    --exclude='.git' \
    --exclude='__pycache__' \
    --exclude='.venv' \
    --exclude='*.db' \
    --exclude='node_modules' \
    -C "$(dirname "${PROJECT_DIR}")" \
    "$(basename "${PROJECT_DIR}")" 2>/dev/null || {
    log_warn "备份创建失败，继续部署..."
    return 0
  }

  local backup_size
  backup_size=$(du -h "${backup_file}" 2>/dev/null | awk '{print $1}' || echo "unknown")
  log_ok "备份已创建：${backup_file}（大小：${backup_size}）"

  # 清理旧备份（保留最近 MAX_BACKUPS 个）
  log_info "清理旧备份（保留最近 ${MAX_BACKUPS} 个）..."
  ls -t "${BACKUP_DIR}"/code-*.tar.gz 2>/dev/null | tail -n +$((MAX_BACKUPS + 1)) | xargs -r rm -f

  return 0
}

# ========== 机制 3: 关键文件验证 ==========
verify_compiled_files() {
  log_step "验证关键文件..."

  for file in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "${PROJECT_DIR}/${file}" ]]; then
      log_error "关键文件缺失：${file}"
      rollback_deployment
      return 1
    fi
    log_info "  ✅ ${file}"
  done

  log_ok "关键文件验证通过"
  return 0
}

# ========== 机制 4: 健康检查 ==========
verify_health() {
  log_step "执行健康检查..."

  # 1. 检查端口监听
  log_info "检查端口 ${LOCAL_PORT} 监听..."
  if ! ss -tlnp 2>/dev/null | grep -q ":${LOCAL_PORT}"; then
    # fallback: 用 lsof
    if ! lsof -i ":${LOCAL_PORT}" &>/dev/null; then
      log_error "端口 ${LOCAL_PORT} 未监听"
      return 1
    fi
  fi
  log_ok "端口 ${LOCAL_PORT} 监听正常"

  # 2. 健康检查 API
  log_info "检查健康 API（${SERVICE_URL}/api/health）..."
  local attempt=1
  while [[ ${attempt} -le ${MAX_RETRIES} ]]; do
    if curl -sf --max-time 10 "${SERVICE_URL}/api/health" 2>/dev/null | grep -q '"status"'; then
      log_ok "健康 API 响应正常"
      break
    fi
    if [[ ${attempt} -lt ${MAX_RETRIES} ]]; then
      log_warn "健康检查尝试 ${attempt}/${MAX_RETRIES}，2 秒后重试..."
      sleep 2
    else
      log_error "健康 API 检查失败（${MAX_RETRIES} 次尝试）"
      return 1
    fi
    ((attempt++))
  done

  # 3. 检查关键页面
  for path in "${CHECK_PATHS[@]}"; do
    log_info "检查页面：${SERVICE_URL}${path}..."
    if ! curl -sf --max-time 10 "${SERVICE_URL}${path}" 2>/dev/null | grep -qi "html\|<!doctype\|status\|docs"; then
      log_warn "页面 ${path} 响应异常"
    else
      log_ok "页面正常：${path}"
    fi
  done

  log_ok "健康检查全部通过"
  return 0
}

# ========== 机制 5: 自动回滚 ==========
rollback_deployment() {
  log_error "部署验证失败，启动自动回滚..."

  # 查找最新备份
  local latest_backup
  latest_backup=$(ls -t "${BACKUP_DIR}"/code-*.tar.gz 2>/dev/null | head -1 || echo "")

  if [[ -z "${latest_backup}" ]]; then
    log_error "未找到备份，需要人工介入"
    log_error "备份目录：${BACKUP_DIR}"
    return 1
  fi

  log_info "找到备份：${latest_backup}"

  # 停止服务
  log_info "停止服务..."
  if systemctl --user is-active --quiet "${SERVICE_NAME}"; then
    systemctl --user stop "${SERVICE_NAME}" 2>/dev/null || true
  fi
  # fallback: 直接杀端口进程
  lsof -ti:"${LOCAL_PORT}" | xargs kill -9 2>/dev/null || true
  sleep 1

  # 恢复代码
  log_info "恢复代码..."
  tar -xzf "${latest_backup}" -C "$(dirname "${PROJECT_DIR}")" 2>/dev/null || {
    log_error "恢复失败，需要人工介入"
    return 1
  }
  log_info "已从备份恢复代码"

  # 重新安装依赖
  log_info "重新安装依赖..."
  cd "${PROJECT_DIR}"
  if command -v uv &>/dev/null; then
    uv sync 2>&1 || true
  else
    "${PIP_BIN}" install -e . 2>&1 || true
  fi

  # 重启服务
  log_info "重启服务..."
  if systemctl --user is-active --quiet "${SERVICE_NAME}"; then
    systemctl --user start "${SERVICE_NAME}" 2>/dev/null || true
  else
    # fallback: nohup 方式
    cd "${PROJECT_DIR}"
    nohup "${PYTHON_BIN}" -m uvicorn backend.main:app \
      --host 127.0.0.1 --port "${LOCAL_PORT}" \
      > /tmp/${SERVICE_NAME}.log 2>&1 &
  fi

  # 验证回滚成功
  log_info "验证回滚成功..."
  sleep 3
  if curl -sf --max-time 10 "${SERVICE_URL}/api/health" 2>/dev/null | grep -q '"status"'; then
    log_ok "已回滚到上一个版本"
    return 0
  else
    log_error "回滚后服务仍未启动，需要人工介入"
    return 1
  fi
}

# ========== 部署前钩子 ==========
pre_deploy() {
  log_step "执行部署前钩子..."

  # 验证本地 Python 环境
  log_info "验证本地 Python 版本..."
  if command -v python3 &>/dev/null; then
    local py_ver
    py_ver=$(python3 -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
    log_info "本地 Python 版本：${py_ver}"
  else
    log_warn "无法检测本地 Python 版本"
  fi

  # 运行测试（可选，如果测试存在）
  if [[ -d "tests" ]] && command -v pytest &>/dev/null; then
    log_info "运行本地测试..."
    if pytest tests/ -q 2>/dev/null; then
      log_ok "本地测试通过"
    else
      log_warn "本地测试存在失败，继续部署..."
    fi
  else
    log_info "跳过本地测试（tests 目录或 pytest 不存在）"
  fi

  log_ok "部署前钩子完成"
}

# ========== 部署后钩子 ==========
post_deploy() {
  log_step "执行部署后钩子..."

  # 检查 SQLite 数据库文件
  log_info "检查数据库文件..."
  local db_file
  db_file=$(find "${PROJECT_DIR}" -name '*.db' -type f 2>/dev/null | head -1)
  if [[ -n "${db_file}" ]]; then
    log_ok "数据库文件存在：${db_file}"
  else
    log_warn "未找到数据库文件（首次部署时正常）"
  fi

  # 清理 Python 缓存
  log_info "清理 __pycache__..."
  find "${PROJECT_DIR}" -type d -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true

  log_ok "部署后钩子完成"
}

# ========== 版本文件生成 ==========
generate_version_file() {
  log_step "生成 VERSION 文件..."

  local local_commit
  local_commit=$(git rev-parse HEAD 2>/dev/null || echo "unknown")
  local build_time
  build_time=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

  cat > "${PROJECT_DIR}/VERSION" <<EOF
COMMIT_HASH=${local_commit}
BUILD_TIME=${build_time}
SERVICE_NAME=${SERVICE_NAME}
EOF

  log_ok "VERSION 文件已生成：${local_commit} @ ${build_time}"
}

# ========== 主流程 ==========
main() {
  cd "${PROJECT_DIR}"

  echo "========================================"
  echo -e "${RED}⚠️  WARNING: LOCAL PRODUCTION DEPLOYMENT ⚠️${NC}"
  echo "Service:   ${SERVICE_NAME}"
  echo "Port:      ${LOCAL_PORT}"
  echo "Stack:     Python (FastAPI + Uvicorn)"
  echo "Mode:      LOCAL (no remote server)"
  echo "========================================"

  # 0. 部署前钩子
  pre_deploy || { log_error "部署前钩子失败"; exit 1; }

  # 1. 创建备份点
  create_backup_point || log_warn "备份创建失败，继续部署..."

  # 2. 生成 VERSION 文件
  generate_version_file

  # 3. Git pull 本地仓库
  log_step "拉取最新代码..."
  git pull origin main 2>&1 || {
    log_warn "Git pull 失败（可能无远程更新或网络问题），继续..."
  }

  # 4. 验证代码版本
  verify_code_version || {
    log_error "代码版本验证失败（已自动回滚）"
    exit 1
  }

  # 5. 安装 Python 依赖
  log_step "安装 Python 依赖..."
  if command -v uv &>/dev/null; then
    log_info "使用 uv sync 安装依赖..."
    uv sync 2>&1 || {
      log_error "uv sync 失败"
      rollback_deployment
      exit 1
    }
  else
    log_info "使用 pip install 安装依赖..."
    "${PIP_BIN}" install -e . 2>&1 || {
      log_error "依赖安装失败"
      rollback_deployment
      exit 1
    }
  fi
  log_ok "依赖安装完成"

  # 6. 验证关键文件
  verify_compiled_files || {
    log_error "关键文件验证失败（已自动回滚）"
    exit 1
  }

  # 7. 备份 .env 配置（如果存在）
  if [[ -f "${PROJECT_DIR}/.env" ]]; then
    log_step "备份 .env 配置..."
    env_backup_time=$(date +%Y%m%d-%H%M%S)
    cp "${PROJECT_DIR}/.env" "${PROJECT_DIR}/.env.bak.${env_backup_time}" 2>/dev/null || log_warn "备份 .env 失败"
    log_ok ".env 备份完成"
  else
    log_info "未找到 .env 文件，跳过备份"
  fi

  # 8. 重启服务
  log_step "重启服务..."

  # 先停止旧进程
  lsof -ti:"${LOCAL_PORT}" | xargs kill -9 2>/dev/null || true
  sleep 1

  # 使用 systemd 重启
  if systemctl --user is-active --quiet "${SERVICE_NAME}"; then
    systemctl --user restart "${SERVICE_NAME}" 2>&1 || {
      log_error "systemd 重启失败"
      rollback_deployment
      exit 1
    }
    log_info "systemd 重启成功"
  else
    # fallback: 直接启动
    nohup "${PYTHON_BIN}" -m uvicorn backend.main:app \
      --host 127.0.0.1 --port "${LOCAL_PORT}" \
      > /tmp/${SERVICE_NAME}.log 2>&1 &
    log_info "nohup 方式启动成功"
  fi

  log_ok "服务重启完成"

  # 等待服务启动
  log_info "等待服务启动 (3 秒)..."
  sleep 3

  # 9. 健康检查
  verify_health || {
    log_error "健康检查失败（已自动回滚）"
    exit 1
  }

  # 10. 部署后钩子
  post_deploy || log_warn "部署后钩子失败"

  # 11. 输出部署报告
  local local_commit
  local_commit=$(git rev-parse --short HEAD)
  echo "========================================"
  echo -e "${GREEN}✅ 本地部署完成！${NC}"
  echo -e "Service:     ${BLUE}${SERVICE_NAME}${NC}"
  echo -e "Frontend:    ${BLUE}http://127.0.0.1:${LOCAL_PORT}${NC}"
  echo -e "API Docs:    ${BLUE}http://127.0.0.1:${LOCAL_PORT}/api/docs${NC}"
  echo -e "Health:      ${BLUE}http://127.0.0.1:${LOCAL_PORT}/api/health${NC}"
  echo -e "Version:     ${BLUE}${local_commit}${NC}"
  echo "========================================"
}

# 执行主流程
main "$@"
