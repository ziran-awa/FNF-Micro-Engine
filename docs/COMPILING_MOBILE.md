# 为移动设备编译 Friday Night Funkin'

开始之前，**请先确保游戏能在桌面端构建成功**。
如果还没做，请先看 [COMPILING.md](./COMPILING.md)。

## Android

0. **新建一个文件夹** —— 用来存放 Android 工具链（记住放在哪里！）。
1. **以管理员身份打开终端。**
2. 在终端里执行（把路径换成你自己的文件夹）：
   ```bash
   setx ANDROID_HOME "C:\path\to\your\folder" /M
   ```
3. 下载 [Android Studio 命令行工具](https://developer.android.com/studio#command-line-tools-only)。
4. 把 ZIP 解压到第 1 步建的文件夹里。
5. （可选）如有必要，关闭并重新打开终端。
6. 执行：
   ```bash
   sdkmanager --install "build-tools;35.0.0" "ndk;29.0.13113456" "platforms;android-29" "platforms;android-35"
   ```
   - 最新版 NDK 与 Lime 不兼容，必须用这里指定的旧版本。
7. 下载并安装 [JDK 17 (MSI)](https://adoptium.net/temurin/releases/?version=17&os=windows)。
8. 执行：
   ```bash
   lime setup android
   ```
   被问到时填这些：
   - **Android SDK：** `C:\path\to\your\folder`
   - **Android NDK：** `C:\path\to\your\folder\ndk\29.0.13113456`
   - **JDK：** `C:\Program Files\Java\jdk-17`

9. 现在构建游戏：
    ```bash
    lime test android
    ```


### macOS

0. **新建一个文件夹** —— 用来存放 Android 工具链（记住放在哪里！）。
1. 打开**终端**（Command ⌘ + 空格 → 输入 “terminal” → 回车）。
2. 在终端里执行：
   ```bash
   cd /path/to/your/folder
   export ANDROID_HOME=/path/to/your/folder
   export PATH=$PATH:$ANDROID_HOME/cmdline-tools:$ANDROID_HOME/cmdline-tools/bin:$ANDROID_HOME/platform-tools
   ```
3. 下载 [Android Studio 命令行工具](https://developer.android.com/studio#command-line-tools-only)。
4. 把 ZIP 解压到第 1 步建的文件夹里。
5. （可选）如有必要，重启终端。
6. 执行：
   ```bash
   sdkmanager --install "build-tools;35.0.0" "ndk;29.0.13113456" "platforms;android-29" "platforms;android-35"
   ```
7. 下载并安装 [JDK 17 for macOS](https://adoptium.net/temurin/releases/?os=mac&version=17)。
8. 执行：
   ```bash
   lime setup android
   ```
   被问到时填这些：
   - **Android SDK：** `/path/to/your/folder`
   - **Android NDK：** `/path/to/your/folder/ndk/28.0.13004108`
   - **JDK：** `/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home`
     _（如果没问 JDK，不用管，跳过即可。）_

9. 构建游戏：
    ```bash
    lime test android
    ```

## iOS
注意：只能在运行 MacOS 的电脑上为 iOS 构建游戏。

0. 先把桌面版构建成功，确认一切正常。参见 [COMPILING.md](./COMPILING.md)。
1. 在 Mac 上从 App Store 安装 Xcode。
2. 下载 iPhone SDK（打开 Xcode 后第一个弹出的就是）。
3. 打开一个终端标签页，执行 `lime test ios -xcode`
4. 想在真机 iOS 设备上运行，你需要自己签名一份！这需要 Apple Developer 账号，抱歉。
   - 想用 iOS 模拟器而不是真机，把 `-xcode` 换成 `-simulator`

### iOS 疑难排查

- **A required plugin failed to load. Please ensure system content is up-to-date — try running 'xcodebuild -runFirstLaunch'.**
确认 iOS SDK 已安装，见第 2 步。

- **error: No Accounts: Add a new account in Accounts settings. (in target 'Funkin' from project 'Funkin')**

打开 XCode，按 CMD+, 进入设置，选择 Accounts，添加一个 Apple ID。

- error: No Account for Team "Z7G7AVNGSH". Add a new account in Accounts settings or verify that your accounts have valid credentials.

打开 `project.hxp`，把 `IOS_TEAM_ID` 改成你自己团队的 ID。

- error: Failed Registering Bundle Identifier: The app identifier "me.funkin.fnf" cannot be registered to your development team because it is not available.

`me.funkin.fnf` 这个标识符已被官方应用注册，个人开发团队无法使用。打开 `project.hxp`，把 `PACKAGE_NAME` 改成一个唯一值。

- error: No profiles for 'me.funkin.fnf' were found: Xcode couldn't find any iOS App Development provisioning profiles matching 'me.funkin.fnf'
