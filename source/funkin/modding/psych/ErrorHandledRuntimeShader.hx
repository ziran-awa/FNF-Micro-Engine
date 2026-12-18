package funkin.modding.psych;

import flixel.addons.display.FlxRuntimeShader;
#if lime
import lime.graphics.opengl.GL;
import lime.graphics.opengl.GLProgram;
#end

/**
 * 一个「编译失败也不把游戏打崩」的 runtime shader。
 *
 * ### 为什么要它
 *
 * openfl 的 `Shader.__createGLProgram` 在 GLSL 编译/链接失败时只 `Log.error`，
 * 然后照样返回一个 program 对象。拿这个无效 program 去绘制，轻则一片黑，
 * 重则驱动挂帧（Windows 报「显示驱动程序已停止响应」= TDR）。
 *
 * Psych 的做法是包一层 `ErrorHandledShader`：覆盖 `__createGLProgram`，用 try/catch
 * 把异常吃掉、返回 `null`，让引擎自己跳过这次绘制，游戏继续跑。
 * 本类照 `source-p/shaders/ErrorHandledShader.hx` 的 `ErrorHandledRuntimeShader` 移植，
 * 只保留 runtime（带源码字符串）的那一半——我们全部 shader 都是运行时读文件的。
 *
 * @see source-p/shaders/ErrorHandledShader.hx
 * @see funkin.modding.psych.PsychShader
 */
class ErrorHandledRuntimeShader extends FlxRuntimeShader
{
  /// 给日志用的名字（shader 文件名或路径）。
  public var shaderName:String = '';

  /// 编译失败时回调；`PsychShader` 用它写 `psychlua.log`。
  public dynamic function onError(error:Dynamic):Void {}

  public function new(?shaderName:String, ?fragmentSource:String, ?vertexSource:String)
  {
    this.shaderName = shaderName == null ? 'unnamed' : shaderName;
    super(fragmentSource, vertexSource);
  }

  /**
   * openfl 在这里真正编译/链接 GLSL。失败时**不要把异常抛给渲染循环**。
   *
   * 注意不能返回 `null`：openfl 的 `__initGL` 只判 `program != null`（Program3D 对象），
   * 随后照样 `gl.getUniformLocation(glProgram, ...)`；`glProgram` 为 null 时那是原生空指针。
   * 返回一个**空的 program** 最安全：所有 location 查出来是 -1，
   * flixel 侧等于「这个 shader 没有可用参数」，既不崩也不会画出坏像素。
   *
   * 真正的「能不能用」由 {@link PsychShader.validateGlsl} 在挂载前判掉（它真编译查
   * COMPILE/LINK_STATUS）——这一层只兜 GL 上下文异常这类运行时意外。
   */
  #if lime
  override function __createGLProgram(vertexSource:String, fragmentSource:String):GLProgram
  {
    try
    {
      return super.__createGLProgram(vertexSource, fragmentSource);
    }
    catch (error:Dynamic)
    {
      onError(error);
      return GL.context == null ? null : GL.context.createProgram();
    }
  }
  #end
}
