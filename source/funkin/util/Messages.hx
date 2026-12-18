package funkin.util;

import sys.io.Process;
import sys.FileSystem;
import haxe.io.Path;

/**
 * 跨平台桌面通知工具
 * 用法：Messages.show("标题", "内容");
 */
class Messages
{
  /**
   * 发送桌面通知
   * @param title   通知标题
   * @param message 通知内容
   * @return true 表示成功发送，false 表示失败或无可用通知方式
   */
  public static function show(title:String, message:String):Bool
  {
    var os = Sys.systemName();
    return if (os == "Windows") sendWindows(title, message) else false;
  }

  // ---------- Windows ----------
  private static function sendWindows(title:String, message:String):Bool
  {
    // 尝试使用 Windows 10/11 的 Toast 通知（需要 PowerShell 脚本）
    // 如果失败，回退到 msg 命令（仅对当前用户控制台）
    // 首先尝试 Toast（更友好）
    if (tryWindowsToast(title, message)) return true;

    // 回退：使用 msg 命令（仅当有交互式会话时）
    return tryWindowsMsg(title, message);
  }

  private static function tryWindowsToast(title:String, message:String):Bool
  {
    // 使用 PowerShell 发送 Toast 通知
    // 需确保系统支持（Windows 10+ 且通知中心启用）
    var escapedTitle = title.replace("\"", "\'\"");
    var escapedMessage = message.replace("\"", "\'\"");
    var psScript = "[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null\n"
      + "[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null\n\n"
      + "$template = @\"\n"
      + "<toast>\n"
      + "    <visual>\n"
      + "        <binding template=\"ToastText02\">\n"
      + "            <text id=\"1\">" + escapedTitle + "</text>\n"
      + "            <text id=\"2\">" + escapedMessage + "</text>\n"
      + "        </binding>\n"
      + "    </visual>\n"
      + "</toast>\n"
      + "\"@\n\n"
      + "$xml = New-Object Windows.Data.Xml.Dom.XmlDocument\n"
      + "$xml.LoadXml($template)\n"
      + "$toast = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier(\"Friday Night Funkin'\")\n"
      + "$toast.Show($xml)\n";

    try
    {
      var proc = new Process("powershell", ["-Command", psScript]);
      var exitCode = proc.exitCode();
      proc.close();
      return exitCode == 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  private static function tryWindowsMsg(title:String, message:String):Bool
  {
    // msg * "标题: 消息" （仅对当前会话的所有用户，需管理员权限？）
    // 这里简化：使用 msg 命令，但可能不适用于所有情况
    try
    {
      var proc = new Process("msg", ["*", title + ": " + message]);
      var exitCode = proc.exitCode();
      proc.close();
      return exitCode == 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  // ---------- macOS ----------
  private static function sendMac(title:String, message:String):Bool
  {
    // 使用 osascript 显示通知（需要 macOS 10.9+）
    var script = 'display notification "$message" with title "$title"';
    try
    {
      var proc = new Process("osascript", ["-e", script]);
      var exitCode = proc.exitCode();
      proc.close();
      return exitCode == 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  // ---------- Linux ----------
  private static function sendLinux(title:String, message:String):Bool
  {
    // 尝试多种通知命令
    // 1. notify-send（最常用）
    if (tryNotifySend(title, message)) return true;

    // 2. 其他通知方式（如 zenity, kdialog）可以扩展
    return false;
  }

  private static function tryNotifySend(title:String, message:String):Bool
  {
    // 检查 notify-send 是否存在
    if (!commandExists("notify-send")) return false;

    try
    {
      var proc = new Process("notify-send", ["-a", "Friday Night Funkin'", title, message]);
      var exitCode = proc.exitCode();
      proc.close();
      return exitCode == 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }

  // ---------- 辅助工具 ----------
  private static function commandExists(cmd:String):Bool
  {
    // 使用 which 检查命令是否存在
    try
    {
      var proc = new Process("which", [cmd]);
      var exitCode = proc.exitCode();
      proc.close();
      return exitCode == 0;
    }
    catch (e:Dynamic)
    {
      return false;
    }
  }
}
