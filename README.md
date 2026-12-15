# ⚙️ AI-CICD-WorkFlow

![CI/CD](https://github.com/Galen-Chu/AI-CICD-WorkFlow/actions/workflows/ci-cd.yml/badge.svg)
![CodeQL](https://github.com/Galen-Chu/AI-CICD-WorkFlow/actions/workflows/codeql.yml/badge.svg)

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
| `.github/workflows/dependabot-automerge.yml` | dev 相依選擇性自動合併 |
| `docs/DESIGN.md` | 設計方向與規格 |
| `.trivyignore` | 映像掃描豁免（附原因與移除條件） |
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
（Settings → Environments → production 設定），部署憑證為 repo 層的
`FLY_API_TOKEN`（deploy-scoped，經 `secrets: inherit` 傳入部署 workflow）。

### ✈️ 部署目標：Fly.io · 運行中

**Live：https://ai-cicd-workflow.fly.dev**（iad 區、256MB shared VM、常駐一台）
部署完全由管線管理：push 到 main → 閘門 → 核可 → flyctl 以 rolling 策略部署
SHA 映像 → 線上 `/health` 煙霧測試。所需 secret（`FLY_API_TOKEN`，repo 層，
經 `secrets: inherit` 傳入 deploy workflow）已設定完成。

觸發與排程的完整說明見 `docs/DESIGN.md` →「Triggers & Cadence」：
線上服務只在 push 到 main（經核可）或手動 dispatch 時更新；每週排程
（CodeQL 重掃、Dependabot 依賴檢查）皆為掃描性質，不會部署。
Dependabot 純 dev 相依（僅 `requirements-dev.txt`）的 PR 會在雙綠後
自動合併（`dependabot-automerge.yml`）；正式相依一律人工。

GHCR 套件已設為 public（內容皆為公開程式碼），Fly 可匿名拉取映像；
若日後改回 private，需另設 `DOCKER_AUTH_CONFIG`（作法見 docs/DESIGN.md →
Deployment）。若 deploy 拉取映像檔時出現權限錯誤，到 GitHub 套件頁面 →
Package settings → Manage Actions access，把此 repo 加入並授權 Read 即可。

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
