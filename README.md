# MemProbe — LiveContainer 記憶體上限驗證

## 這支 App 在驗什麼

一句話:LiveContainer 容器裡的 App,最多能吃到幾 GB 記憶體才會被 iOS 殺掉。

過關線 = **Gemma 3n E2B 4-bit 量化,含 KV cache 與影像編碼器,執行期實際約 2.5–3 GB**。這支 App 一啟動就會用 `os_proc_available_memory()` 直接算出「推估 jetsam 上限」顯示在畫面最上方,不用等被殺掉才知道答案；下面的壓力測試(持續配置記憶體直到被系統強制關閉)是交叉驗證用的第二層。

沒有 Mac 也沒關係——這裡的程式碼已經寫好,交給 GitHub Actions 的 macOS runner 編譯,你只需要 push、下載、side load、看結果。

## ① 建 repo 與 push

這份 repo 已經在本機 `git init` + commit 過一次(Jarvis 做的),預設 branch 是 `master`。到 GitHub 開一個 **private repo**,名字例如 `lc-memprobe`,**不要**勾選自動產生 README / .gitignore(會跟現有檔案衝突)。

```bash
cd C:\works\projects\lc-memprobe
git remote add origin https://github.com/<你的帳號>/lc-memprobe.git
git push -u origin master
```

`.github/workflows/build.yml` 的 push 觸發條件已對應設成 `master`。

push 完 GitHub Actions 會自動觸發編譯,也可以到 repo 的 **Actions** 分頁手動按 **Run workflow**。

## ② 下載 artifact

repo → **Actions** 分頁 → 點最新一次成功(綠勾)的 run → 頁面最下方 **Artifacts** → 下載 `MemProbe-ipa`。

> 下載下來是 **`.zip`**,裡面才是兩個 `.ipa`(`MemProbe-unsigned.ipa` 和 `MemProbe-adhoc.ipa`)。在 iPhone 上用 Safari 下載後,到「檔案」App 長按 zip → **解壓縮**。private repo 需要在 Safari 先登入 GitHub 才下載得到。

## ③ 匯入 LiveContainer

1. 開 LiveContainer → 右上角 **+** → 選 `MemProbe-unsigned.ipa`
2. 若匯入或啟動失敗,改試 `MemProbe-adhoc.ipa`
3. 若出現 JIT-less 模式相關錯誤:LiveContainer 設定 → **JIT-Less Mode Diagnose** 檢查;通過的話到 app 設定按 **Force Re-sign**

## ④ 驗證步驟(兩輪,不是一輪)

### 輪次 A — 現況基準線(先做這個)

1. 開 MemProbe,**先看最上面那張卡的「推估 jetsam 上限」**——這就是答案,不用等被殺
2. 按「複製完整 log」,把內容貼回來給 Jarvis
3. 再做壓力測試交叉驗證:chunk 選 `128 MB`、配置間隔 `700 ms`、「寫入頁面」保持開啟 → 按「開始配置」
4. **手機放著不要動,盯著數字爬**。App 突然消失 = 被 jetsam 殺了
5. 重開 MemProbe → 第二張卡會顯示「上一輪在 X MB 時被系統終止」→ 記下這個數字

### 輪次 B — 掛上 Increased Memory Limit 之後

這一輪才是決定成敗的關鍵。用社群工具 **Get More Ram**：

1. 取得 `Entitlement.ipa`(搜尋 "Get More Ram LiveContainer"),匯入 LiveContainer 並啟動
2. Settings → Sign In,用**簽 LiveContainer 的那組 Apple 帳號**登入(閃退就重試)
3. App IDs → Refresh → 點 `com.kdt.livecontainer.<你的 TEAMID>` → **Add Increased Memory Limit**
4. **若清單裡還有 `…LiveProcess`,同樣做一次**(多工/獨立 process 用的,漏掉就白做)
5. 回 SideStore/AltStore(或你當初側載 LiveContainer 的工具)**用 .ipa 重新安裝 LiveContainer**(只按 Refresh **無效**)
6. 驗證:LiveContainer 設定 → JIT-Less Mode Diagnose → **Entitlement File**,看 `com.apple.developer.kernel.increased-memory-limit` 是否為 YES
7. 重跑輪次 A 的 1–5 步,比較數字

> **輪次 B 能不能做,取決於當初怎麼側載 LiveContainer**:如果是用自己的 Apple ID(SideStore/AltStore)裝的,Get More Ram 可行；如果是用第三方線上簽名服務或別人的企業憑證裝的,這個 entitlement 掛不上去,只能拿輪次 A 的數字做決策。

## ⑤ 判讀標準

| 推估上限 | 判定 | 後續 |
|---|---|---|
| **< 2.0 GB** | 🔴 不可行 | 本機大模型路線在 LiveContainer 內不成立 → 退雲端 API,或改走正式簽署的原生 App |
| **2.0 – 3.4 GB** | 🟡 勉強 | 只有 Gemma E2B 4-bit 有機會,零餘裕。必須嚴格壓縮輸入影像解析度、限制 KV cache 長度,且要用 mmap 讀權重而非整份載入 |
| **≥ 3.5 GB** | 🟢 可行 | E2B / Qwen 4B 都有空間,可以往下做 |

## ⑥ 已知的判讀陷阱(務必看過再判讀結果)

- **「寫入頁面」一定要開著**。關掉的話 `malloc` 只是拿虛擬位址,頁面沒被寫髒就不算 resident、不計入 `phys_footprint`,你會「配置到 20 GB 都沒事」——那是假的。這個開關留著就是給你親眼看兩者差別用的。
- **LiveContainer 自己的 footprint 要扣掉**。guest app 跑在 LC 的 process 裡,LC 的 UI 本身就吃掉一部分額度。畫面上的 footprint 是「LC + MemProbe」的總和。
- **`malloc 回傳 NULL` ≠ 被 jetsam 殺**。前者是虛擬位址空間耗盡,那要的是 `extended-virtual-addressing` 這個**另一個**entitlement,跟記憶體上限是兩回事,App 裡會清楚標示是哪一種情況。
- 同一台機器不同時間跑會有 ±10% 波動(系統當下狀態影響),建議跑兩三次取最低值當保守估計。

## 已知風險與備案

| 風險 | 備案 |
|---|---|
| `brew install xcodegen` 在 runner 上失敗/超時 | 改抓 release 預編譯檔:`curl -L -o xg.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.46.0/xcodegen.zip && unzip -q xg.zip` |
| `-scheme` 找不到 scheme | 改 `-target MemProbe`,`build` action 不需要 scheme |
| LiveContainer 拒收 unsigned ipa | 改用 `MemProbe-adhoc.ipa`;再不行用當初側載 LiveContainer 的那套工具直接裝 MemProbe(順便得到「原生簽署」的對照組數字,反而是加分) |
| Get More Ram 掛不上去 | 以輪次 A 為準做決策。若 A < 2 GB 且 B 走不通,直接判定 LiveContainer 路線出局 |
| `os_proc_available_memory` 讀不到(dlsym 解析失敗) | 主答案卡顯示 n/a,壓力測試仍然有效(第二層),照樣拿得到數字,只是要等被殺 |

**如果結論是紅燈,替代架構(排序不代表優先順序,依實際狀況選)**:

1. **雲端 API 翻譯**——最直接,但有連線/成本/隱私成本
2. **本機 OCR + 雲端翻譯**——用 Apple `VNRecognizeTextRequest` 做 OCR(免費、離線、極省記憶體),只把辨識出的文字送雲端翻譯,流量與成本都比送圖低一到兩個量級
3. **換更小的純文字翻譯模型**(1B 以下)+ 本機 OCR,記憶體需求降到約 800 MB
4. **放棄 LiveContainer,走正式側載**——自己的開發者帳號簽名的 App 才拿得到官方 entitlement 路徑
