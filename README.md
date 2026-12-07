# 拍词 · iOS 原生版

SwiftUI 重写版，与 `photoword`（Flutter 版）并列存在，用于对比两种写法的差异。

- UI：SwiftUI（NavigationStack / material 底栏 / contextMenu / 原生 alert）
- 抠图：U2Netp `.tflite` + TensorFlowLiteSwift，两遍精抠算法
- 识别：MobileNet `.tflite` + 1000 类词表 / 335 条中文对照
- 存储：Documents 下 JSON + media 目录
- 构建：XcodeGen 生成工程 → CocoaPods 装 TFLite → GitHub Actions 出未签名 ipa
