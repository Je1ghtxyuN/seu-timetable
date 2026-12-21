# SEU Timetable · 东南大学课表导出

在 Mac 或 Windows 上把当前学期的个人课表导出为 **iCalendar（`.ics`）文件**，再导入 Apple 日历、Google 日历、Outlook 或其他支持 [iCalendar 标准](https://datatracker.ietf.org/doc/html/rfc5545) 的应用。

打开工具，在学校页面登录，进入「本研课表 → 个人课表」，确认学期和课程数量后即可导出。**导出文件无需日历权限**。Mac 还可以直接写入系统日历。

**[下载 Mac 版](https://github.com/Je1ghtxyuN/seu-timetable/releases/latest/download/SEU-Calendar-macOS.zip)** · **[下载 Windows x64 版](https://github.com/Je1ghtxyuN/seu-timetable/releases/latest/download/SEU-Calendar-Windows-x64.zip)**

**只导入当前学期**，包括已经上过的课。程序按北京时间和[东南大学校历](https://seugs.seu.edu.cn/_upload/article/files/ff/94/32982d734cbdb10a9ab4a336b19f/66a798f1-6041-48cb-8a17-c6be89046797.pdf)核对页面学期。若页面显示往期或下学期，请切换到当前学期再读取。

## Mac

1. macOS 14 及以上，支持 Intel 和 Apple 芯片。解压后打开 **SEU Calendar.app**，用内置的 WebKit 窗口登录，无需 Chrome。
2. 进入个人课表，等当前学期完整显示后点击 **读取课表**，核对上课次数和前几次课。
3. 选择 **直接添加到日历** 或 **保存 .ics**。成功后登录窗口自动关闭。

直接添加需要完整日历权限，用于查重和写入。应用在默认日历账户下创建或复用「东南大学课表」。想在 iPhone 同步，请先确认 Mac 默认日历属于同一 iCloud 账户。拒绝授权或无法写入时可以改存文件。只导出文件不会请求日历权限。

下载版采用本地签名，未经 Apple 公证。若系统阻止打开，可核验来源后在「系统设置 → 隐私与安全性」中查看打开选项，或自行编译。

## Windows

1. 下载上方 Windows x64 压缩包，**全部解压**，双击 **Start.cmd**。已包含 Node.js 运行时和 Playwright Core。优先使用已安装的 Edge，也可使用 Chrome。
2. 在新窗口中登录并打开个人课表。只保留一个课表标签页，等课程加载完成。
3. 回到黑色命令窗口按 **回车** 读取。核对学期和次数，输入 **y** 并回车保存，也可以返回重选。
4. 文件保存在用户目录的 **Downloads** 文件夹。脚本会关闭本次启动的浏览器并尝试定位文件。

## 把 `.ics` 导入常用日历

建议先创建一个名为「东南大学课表」的日历，导入时选它作为目标。这样换学期时可以单独隐藏或移除整张课表。

| 使用的日历 | 导入方法 |
| --- | --- |
| [Google 日历](https://support.google.com/calendar/answer/37118?hl=zh-Hans) | 在电脑浏览器里打开 Google 日历，进入「设置 → 导入和导出」，选择文件和目标日历，点击「导入」。Android 手机开启同一账号的日历同步后即可查看。 |
| [Outlook 网页版](https://support.microsoft.com/en-us/office/import-or-subscribe-to-a-calendar-in-outlook-com-or-outlook-on-the-web-cff1429c-5af6-41ec-a5b4-74f2c278e98c) | 打开「日历 → 添加日历 → 从文件上传」，选择文件和目标日历，然后导入。 |
| [iPhone 上的 Apple 日历](https://support.apple.com/en-euro/guide/iphone/ipha0d932e96/27/ios/27) | 把文件作为邮件附件发给自己，在 iPhone 自带的「邮件」中打开附件，按提示添加到目标日历。 |
| [Mac 上的 Apple 日历](https://support.apple.com/zh-cn/guide/calendar/icl1023/mac) | 打开「日历」，选择「文件 → 导入」，选中导出的文件和目标日历。若已用工具直接写入，则无需再导入。 |

**文件导入是一次性的。** 教务系统调课后，已导入的事件不会自动更新。重复导入可能产生重复事件。Mac 直接写入时会跳过专用日历中匹配的课程，但不会删除退选课程。

每次上课对应一个事件，包含课程名、教室、教师、周次和节次。工具按北京时间排课，文件使用 UTC 时间，日历应用按其显示时区呈现。

## 隐私和校历

- 非官方工具。请在学校页面输入账号。使用临时浏览会话，解析和生成在本机完成，无需向作者上传课表。日历账户可能同步事件，导出文件包含个人行程，请谨慎分享。
- 校历规则沿用 [mplan](https://github.com/Je1ghtxyuN/mplan) 的节次时间、暑期截止日、秋季停课与补课安排。当前校历覆盖 2026–2027 学年，春季按教学周生成，未计入节假日调休。寒暑假和未配置校历的日期会停止导入。维护新学期请更新 [calendar.js](Sources/calendar.js) 并补充测试。
- 已用模拟数据测试浏览器解析和文件生成。尚未完成 Windows 真机、校内账号和真实日历写入联调。

## 从源码运行

Mac 安装 Xcode Command Line Tools 后运行 `./Start.command`。构建通用应用可运行 `./build.sh arm64 x86_64`。
Windows 源码版需安装 Node.js 24 后双击 `Start.cmd`，首次运行会通过 npm 安装锁定依赖。

运行 `npm ci && npm test` 测试日期、文件格式和模拟页面，默认使用本机 Chrome，设置环境变量 `CHANNEL=msedge` 可使用 Edge。Mac 可另行验证 Swift 与 JavaScriptCore 的数据转换。

```sh
mkdir -p build
cp Sources/*.js build/
xcrun swiftc -target "$(uname -m)-apple-macos14.0" Sources/Import.swift Sources/SEULoginFlow.swift Tests/smoke.swift -o build/check
build/check
```

MIT · Windows 下载包另含 Node.js 和 Playwright Core 的许可证。
