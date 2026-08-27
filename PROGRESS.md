---
updated: 2026-08-27
---

# MemProbe / LiveContainer 記憶體上限驗證 — 進度記錄

> 背景與完整技術方案見 `README.md`。這份記錄的是實測進度,方便中斷後接續。

## 裝置資訊

- 機型:`iPhone18,2`
- iOS:26.6
- 實體 RAM:11694 MB(≈11.4 GB)
- 側載工具:**SideStore**(自己的 Apple ID,TEAMID `F696FN6S94`)
- LiveContainer 有兩份安裝:`com.kdt.livecontainer.F696FN6S94`(MemProbe 裝在這個)、`com.kdt.LiveContainer2.F696FN6S94`

## 輪次 A — 基準線(未掛 entitlement)✅ 已完成

**結果:🟡 約 3.3 GB,勉強區間**

- 推估上限(`os_proc_available_memory` 計算)在整段過程中穩定落在 **~3375 MB**,重開後重新量測結果一致(驗證此 API 預測非常準)
- 實測被 jetsam 殺掉的時間點:`footprint=3354MB, avail=21MB` —— 幾乎精準卡在 avail 歸零那一刻,跟 API 預測完全吻合
- 途中 `total=2560MB`(footprint 2706MB)收到過一次系統 memory warning,App 之後又多撐了約 650MB 才真正被殺

**判定**:落在 2.0–3.4GB 的黃燈區間——只夠 Gemma E2B 4-bit,沒有餘裕;Qwen 4B 大機率塞不下。

完整 log 見下方「輪次 A 原始 log」。

## 輪次 B — 掛 Increased Memory Limit entitlement 🔶 進行中

**已完成**:
- [x] 在 Get More Ram 登入 Apple ID(SideStore 那組)
- [x] App IDs → `com.kdt.livecontainer.F696FN6S94` → Add Increased Memory Limit
- [x] App IDs → `com.kdt.livecontainer.F696FN6S94.LiveProcess` → Add Increased Memory Limit

**卡住的地方**:需要讓 SideStore 重新安裝 LiveContainer,才會把新加的 entitlement 真的簽進去。實測發現:
- SideStore 對 LiveContainer 只有 **Deactivate** 選項,沒有「重新安裝」——Deactivate 只是暫停簽名,不會重新請求新的簽署檔,加的權限不會生效
- SideStore App 管理畫面裡也**沒有刪除選項**

**下一步(尚未執行)**:
1. 從 **iOS 系統主畫面**(不是 SideStore 裡面)長按 LiveContainer 圖示 → 移除 App → **刪除 App**(完全解除安裝,不是移到 App 資源庫)
2. ⚠️ 執行前需確認手邊有 LiveContainer 的 `.ipa` 檔案備份,否則刪除後裝不回來
3. 刪除後回 SideStore → 用該 `.ipa` 重新安裝 LiveContainer(全新安裝才會拿到含新 entitlement 的簽署檔)
4. 重新安裝時需要**連上網路**——若身處外面沒 WiFi,可用路由器架的 VPN(WireGuard/Tailscale 那類能讓手機虛擬回到家用區網的方案)接回家,讓手機跟配對的電腦在同一區網,SideStore 才找得到
5. 完成後打開 LiveContainer 設定 → **JIT-Less Mode Diagnose** → 確認 `com.apple.developer.kernel.increased-memory-limit` 顯示 YES
6. 驗證通過後,重新打開 MemProbe(應該還在,LiveContainer 重裝不會動到裡面的 guest app),重跑一次輪次 A 的流程(推估上限卡的數字 + 壓力測試),把新 log 貼回來比對前後差異

## 輪次 A 原始 log(未掛 entitlement,2026-08-27 16:06)

```
[08-27 16:06:18] RUN START chunk=128MB delay=700ms touch=true avail=3354MB
[08-27 16:06:18] ALLOC total=128MB footprint=150MB avail=3225MB
[08-27 16:06:19] ALLOC total=256MB footprint=278MB avail=3097MB
[08-27 16:06:20] ALLOC total=384MB footprint=406MB avail=2969MB
[08-27 16:06:20] ALLOC total=512MB footprint=534MB avail=2841MB
[08-27 16:06:21] ALLOC total=640MB footprint=662MB avail=2713MB
[08-27 16:06:22] ALLOC total=768MB footprint=790MB avail=2585MB
[08-27 16:06:22] ALLOC total=896MB footprint=919MB avail=2456MB
[08-27 16:06:23] ALLOC total=1024MB footprint=1047MB avail=2328MB
[08-27 16:06:24] ALLOC total=1152MB footprint=1175MB avail=2200MB
[08-27 16:06:25] ALLOC total=1280MB footprint=1303MB avail=2072MB
[08-27 16:06:25] ALLOC total=1408MB footprint=1431MB avail=1944MB
[08-27 16:06:26] ALLOC total=1536MB footprint=1559MB avail=1816MB
[08-27 16:06:27] ALLOC total=1664MB footprint=1688MB avail=1687MB
[08-27 16:06:28] ALLOC total=1792MB footprint=1815MB avail=1560MB
[08-27 16:06:28] ALLOC total=1920MB footprint=1943MB avail=1432MB
[08-27 16:06:29] ALLOC total=2048MB footprint=2072MB avail=1303MB
[08-27 16:06:30] ALLOC total=2176MB footprint=2200MB avail=1175MB
[08-27 16:06:31] ALLOC total=2304MB footprint=2328MB avail=1047MB
[08-27 16:06:31] ALLOC total=2432MB footprint=2456MB avail=919MB
[08-27 16:06:32] ALLOC total=2560MB footprint=2584MB avail=791MB
[08-27 16:06:33] MEMWARN total=2560MB footprint=2706MB
[08-27 16:06:33] ALLOC total=2688MB footprint=2712MB avail=663MB
[08-27 16:06:33] ALLOC total=2816MB footprint=2841MB avail=534MB
[08-27 16:06:34] ALLOC total=2944MB footprint=2969MB avail=406MB
[08-27 16:06:35] ALLOC total=3072MB footprint=3097MB avail=278MB
[08-27 16:06:36] ALLOC total=3200MB footprint=3225MB avail=150MB
[08-27 16:06:36] ALLOC total=3328MB footprint=3354MB avail=21MB
[08-27 16:06:49] APP LAUNCH device=iPhone18,2 ios=26.6 ram=11694MB footprint=7MB avail=3368MB lc=true
```

## 判讀標準(照 README)

| 推估上限 | 判定 | 後續 |
|---|---|---|
| < 2.0 GB | 🔴 不可行 | 退雲端 API,或改走正式簽署的原生 App |
| 2.0 – 3.4 GB | 🟡 勉強(**輪次 A 目前在這格**) | 只有 Gemma E2B 4-bit 有機會,零餘裕 |
| ≥ 3.5 GB | 🟢 可行 | E2B / Qwen 4B 都有空間 |
