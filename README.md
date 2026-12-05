# 小白云盘 App

一款基于 **Flutter + Rust** 构建的 Cloudreve v4 跨平台网盘客户端，支持 Android、Windows 和 Linux。项目提供文件管理、上传下载、媒体预览、云端分享与多平台同步等能力，帮助你更方便地访问和管理自己的 Cloudreve 网盘。

## 项目亮点

- **跨平台使用**：覆盖 Android、Windows、Linux，Web 端实验性支持。
- **完整文件管理**：支持文件浏览、搜索、排序、上传、下载、移动、复制、重命名和回收站等操作。
- **高效传输**：支持分片上传、后台下载、暂停恢复和断点续传；桌面端支持拖拽上传。
- **文件预览**：可预览图片、PDF、音视频、Markdown、文本及代码文件。
- **多端同步**：基于 Rust 同步引擎，提供双向同步、单向同步及冲突处理；Windows、Linux 和 Android 还支持各自平台的特色同步能力。
- **分享与扩展功能**：支持分享管理、WebDAV、离线下载等功能（部分能力依赖服务端配置或版本）。
- **现代化界面**：采用 Material 3 设计，支持响应式布局和桌面端操作优化。

## 技术栈

- **客户端**：Flutter、Dart
- **同步引擎**：Rust
- **服务端**：Cloudreve v4（建议使用 v4.15 或更高版本）

## 项目源码

客户端源码及详细功能说明位于 [`cloudreve4_flutter/`](./cloudreve4_flutter/) 目录。运行环境、依赖安装、构建发布和功能清单请参阅其中的 [项目文档](./cloudreve4_flutter/README.md)。

## 开源协议

项目采用 **AGPL-3.0** 开源协议，详情请参阅 [LICENSE](./cloudreve4_flutter/LICENSE)。
