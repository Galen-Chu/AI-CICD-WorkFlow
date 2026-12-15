# ⚙️ AI-CICD-WorkFlow

![CI/CD](https://github.com/Galen-Chu/AI-CICD-WorkFlow/actions/workflows/ci-cd.yml/badge.svg)

> Continuous Integration / Continuous Deployment pipeline scaffold.

---

## 🏗️ Pipeline · 管線

```
[Push / PR] → Lint (ruff) ┐
                          ├→ Docker Build → Trivy 掃描 → Push to GHCR (main, +SBOM/provenance) → Deploy (production env 審核 → pull + smoke test)
          → Test (pytest + coverage + pip-audit) ┘
          → CodeQL (SAST)
```

Lint 與 Test 平行執行；Docker 映像檔先在本機載入並以 Trivy 掃描，
通過 HIGH/CRITICAL 門檻後才以 commit SHA 為 tag 推送到 GHCR（附 SBOM 與
provenance 背書）。Deploy 走 GitHub Environment `production`：部署前需
required reviewer 核准，拉取同一個映像檔並對 `/health` 做 smoke test 後
才執行部署；同一時間只允許一個部署在跑（排隊不互砍）。

### 🛡️ DevSecOps Gates · 安全閘門

| Gate | 攔截點 | 說明 |
|------|--------|------|
| `pip-audit` | test job | 依賴漏洞（OSV，含傳遞依賴） |
| `Trivy` | docker-build job | 映像漏洞，HIGH/CRITICAL 且有修補版本即失敗（已知豁免記錄於 `.trivyignore`，附原因與移除條件） |
| `CodeQL` | 獨立 workflow | 靜態程式碼安全分析（security-extended 規則集） |
| SBOM + provenance | 推送時 | 映像附帶軟體物料清單與建置來源證明 |

---

## 📁 Structure · 結構

| Path | Purpose |
|------|---------|
| `src/app.py` | Minimal Flask app (`/`, `/health`) |
| `tests/` | pytest test suite |
| `Dockerfile` | Container image build |
| `.github/workflows/ci-cd.yml` | Pipeline definition |
| `.github/workflows/deploy.yml` | 可複用部署 workflow（CI 呼叫 + 手動回滾 dispatch） |
| `.github/workflows/codeql.yml` | CodeQL SAST workflow |
| `docs/DESIGN.md` | 設計方向與規格 |
| `fly.toml` | Fly.io 部署設定（app、區域、HTTP 服務） |
| `.github/dependabot.yml` | Weekly dependency updates (pip / actions / docker) |
| `ruff.toml` | Lint + format configuration |
| `.dockerignore` | Docker build exclusions |

---

## 🚀 Local Development · 本地開發

```bash
pip install -r requirements-dev.txt
ruff check src tests        # lint
ruff format --check src tests  # format check（ruff format 可自動修正）
pytest -v --cov=src --cov-fail-under=80   # 測試 + 覆蓋率門檻
pip-audit -r requirements.txt   # 依賴漏洞掃描（OSV，含傳遞依賴）
python -m src.app
```

---

## 🐳 Docker

```bash
docker build -t ai-cicd-workflow .
docker run -p 8000:8000 ai-cicd-workflow
```

---

## 🚢 Deploy · 部署與回滾

`deploy` 定義在可複用的 `.github/workflows/deploy.yml`，有兩個入口：

- **例行部署**：`ci-cd.yml` 在 lint、test、docker-build 全數通過後，於 push 到
  `main` 時以 `${{ github.sha }}` 呼叫它。
- **手動回滾**：Actions → **Deploy** → Run workflow，輸入任一歷史 commit SHA
  （映像以 SHA 為不可變 tag 存於 GHCR，回滾 = 重新部署舊 SHA），並填寫 reason
  供稽核。也可用 CLI：

  ```bash
  gh workflow run deploy.yml -f sha=<舊commit的完整SHA> -f reason="rollback: <原因>"
  ```

部署走 GitHub Environment **`production`**：需 required reviewer 核准才會執行
（Settings → Environments → production 設定），實際目標的憑證放在
**environment secrets**（只綁定 production，不混入 repo 層級）。

### ✈️ 部署目標：Fly.io

App `ai-cicd-workflow` 已透過 Fly Launch UI 建立並完成初次部署（美東 iad 區），
fly.toml 已調整併入 repo（Launch UI 生成的版本將 internal_port 誤設 8080，
已修正為 8000 以對應 gunicorn）。剩下唯一一步——把部署 token 交給管線：

```bash
fly tokens create deploy -a ai-cicd-workflow
# → GitHub Settings → Environments → production → Add secret：FLY_API_TOKEN
```

之後每次 push 到 main（核准後）即由管線部署 SHA 映像，
live URL：https://ai-cicd-workflow.fly.dev

GHCR 套件為 private 時，Fly 另需要拉取憑證：建立一個具 `read:packages`
權限的 classic PAT，在本地產生 DOCKER_AUTH_CONFIG 後加為同環境的 secret：

```bash
echo "{\"auths\":{\"ghcr.io\":{\"auth\":\"$(echo -n 'USERNAME:PAT' | base64)\"}}}"
# 把輸出整段設為 secret DOCKER_AUTH_CONFIG
```

（若日後把 GHCR 套件設為 public——內容皆為公開程式碼——此 secret 可移除。）

若 deploy 拉取映像檔時出現權限錯誤，到 GitHub 套件頁面 → Package settings →
Manage Actions access，把此 repo 加入並授權 Read 即可。

For a full CI/CD toolkit with lint, test, build, deploy, and rollback scripts,
see [program-g-code](https://github.com/Galen-Chu/program-g-code).

---

## 📝 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

---

## 👤 Author

**Galen Chu**

- GitHub: [@Galen-Chu](https://github.com/Galen-Chu)
- LinkedIn: [Galen Chu](https://www.linkedin.com/in/galen-chu-203590b5/)
