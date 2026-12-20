package general.shaders;

/**
 * Minimal Codename Engine compatibility shim. Codename's shader loader calls
 * `crashSave` when a shader fails to compile; here we simply mirror the error
 * to the trace output.
 */
class ErrorHandledShader
{
	public static function crashSave(shaderName:String, error:Dynamic, onError:Dynamic, ?vertexSource:String, ?fragmentSource:String):Void
	{
		trace('[Shader] $shaderName: $error');
	}
}
