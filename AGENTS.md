# AGENTS.md

本仓 = **Typort L13a 的 MoonBit 重写**（上游 [`elaboration-zoo-lsp`](https://github.com/yportne13/elaboration-zoo-lsp)，Rust）。
当前是脚手架阶段：`cmd/main` 只有一行欢迎语，语言实现尚未开始。

## 口径

- **行为对齐上游 L13a**：同一批输入程序，Rust 版与 MoonBit 版必须给出同一个 verdict；
  差异逐条登记，不许「差不多对」。
- **不照搬表示层**：`Rc` / `RefCell` / bump 孪生是 Rust 权衡的产物。按 MoonBit 的语义
  重新设计值层，但**语义规则不能变**——重写的是实现，不是语言。

## 构建

```bash
moon check
moon test
moon run cmd/main
```

## 纪律（继承上游 AGENTS.md）

- 动手前先想清「为什么它不可能再错」；说不清，说明还在打补丁。
- 禁止：特判打补丁、吞错 / 静默降级、panic 当兜底、哨兵值与全局旁路状态。
- 有界防护必须写进文档、失败分档诚实、并有回归测试钉住边界。
- 已知限制写进 README，不许留在代码里不说。
