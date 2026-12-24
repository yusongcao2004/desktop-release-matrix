# Desktop release matrix

[English](README.md) · 简体中文 · [Deutsch](README.de.md)

我用 Paper 这个小型 macOS 文本编辑器，检查当我取消另存为或保存升级时，旧笔记会怎样。两项检查我都针对从发布 ZIP 解压出来的应用运行。示例使用合成的笔记。

## 运行 Paper

我用装了 Command Line Tools 的 macOS。构建使用 clang、Cocoa 和系统自带的 ZIP 工具。我在仓库根目录的同一个 shell 里运行这些命令。构建产物和保存的文档都放进一个新的临时目录。

```sh
work=$(mktemp -d)
./demo/build.sh "$work/build"
/usr/bin/ditto -x -k "$work/build/Paper.zip" "$work/unpacked"
paper="$work/unpacked/Paper.app/Contents/MacOS/Paper"
"$paper" --check-startup
"$paper" --show fixtures/v1-note.json
"$paper" --cancel-save fixtures/v1-note.json
"$paper" --save fixtures/v1-note.json "$work/saved.json"
"$paper" --show "$work/saved.json"
```

两次读取打印出相同的两行。在原始笔记里，文本在 `text` 下面。在 `saved.json` 里，文本在 `document.text` 下面。我用 `--cancel-save` 从终端测试编辑器的取消路径。

## 运行检查

我用系统自带的 Python 3.9.6 及其标准库运行检查。我可以把 `PYTHON` 设为某个解释器的路径。在仓库根目录我运行

```sh
./tests/run.sh
```

检查会把 ZIP 解压到一个空目录，并在一个新进程里运行可执行文件。有一份笔记在 Paper 期望文本的位置放了一个列表。我检查：尝试把它保存覆盖到一个已有文件上时，返回退出码 1，并且该文件的字节保持不变。如果缺少所需的 macOS 工具，测试套件也会返回失败。[完整示例](upgrade-case.md)

## 我验证了什么

我在 Apple silicon 的 macOS 26.2 上从终端运行了打包后的可执行文件。平台矩阵分别记录了打包、启动、文档和主题检查。空单元格表示未测试。[平台矩阵](platform-matrix.csv)

这个 ZIP 只供本地使用。我没有测试经过 Gatekeeper 的下载、用于分发的签名、公证、从 Finder 启动、系统原生保存对话框或窗口外观。我没有在 Windows、Linux 或 Intel Mac 上运行过。
