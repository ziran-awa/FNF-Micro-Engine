package funkin.util.logging;

/**
 * 运行期报错的中文化。
 *
 * 报错的原文来自三个我们改不了的地方：
 *
 * - **hxcpp / 运行时**：`Null Object Reference`、`Stack Overflow`、`Index Out Of Bounds` 这类
 *   由 C++ 侧抛出的致命错误，`__hxcpp_set_critical_error_handler` 只给英文原文；
 * - **LuaJIT**：mod 脚本出错时是 `attempt to index a nil value` 这种固定句式；
 * - **Polymod**：模组加载失败的提示由库内部拼好。
 *
 * 这些字符串是要给玩家看的（崩溃报告、弹窗、模组提示），所以在这里统一过一遍：
 * 认识的整句/句式换成中文，**中文后面括号里保留英文原文**，这样玩家看得懂、
 * 开发者照样能 grep、搜索引擎也还能搜到原句。
 *
 * 只做「认识的」替换：表里没有的原样返回。翻译表是按顺序做子串替换的，
 * 所以较长的句式必须排在较短的前面（`attempt to index a nil value` 在 `attempt to index` 之前），
 * 否则短句先把长句吃掉，替换出来就会带上半截英文。
 */
@:nullSafety
class ErrorText
{
  /**
   * 中英对照表，顺序即匹配顺序。
   */
  static final PHRASES:Array<Phrase> = [
    // ---- 运行时致命错误（hxcpp critical error handler / 系统） ----
    {en: 'Null Object Reference', zh: '空对象引用（访问了值为 null 的对象）'},
    {en: 'Uncatchable Throw', zh: '无法被捕获的异常'},
    {en: 'Stack Overflow', zh: '调用栈溢出（递归太深或无限递归）'},
    {en: 'Stack overflow', zh: '调用栈溢出（递归太深或无限递归）'},
    {en: 'Access Violation', zh: '内存访问冲突（读写了非法地址）'},
    {en: 'Segmentation fault', zh: '段错误（访问了非法内存）'},
    {en: 'SIGSEGV', zh: '段错误（SIGSEGV）'},
    {en: 'Index Out Of Bounds', zh: '数组下标越界'},
    {en: 'Index out of bounds', zh: '数组下标越界'},
    {en: 'Out Of Memory', zh: '内存不足'},
    {en: 'Out of memory', zh: '内存不足'},
    {en: 'malloc failure', zh: '内存分配失败'},
    {en: 'Null Function Pointer', zh: '空函数指针（调用了不存在的函数）'},
    {en: 'NULL function pointer', zh: '空函数指针（调用了不存在的函数）'},
    {en: 'Division by zero', zh: '除以零'},
    {en: 'Division By Zero', zh: '除以零'},
    {en: 'Invalid cast', zh: '类型转换失败'},
    {en: 'Bad cast', zh: '类型转换失败'},
    {en: 'Assertion failed', zh: '断言失败（内部一致性检查未通过）'},
    {en: 'Not Implemented', zh: '尚未实现'},
    {en: 'Could not load module', zh: '无法加载模块'},
    {en: 'Could not create thread', zh: '无法创建线程'},

    // ---- OpenFL / Flash 风格异常 ----
    {en: 'Cannot access a property or method of a null object reference', zh: '访问了空对象的属性或方法'},
    {en: 'Access of undefined property', zh: '访问了未定义的属性'},
    {en: 'Error #1009', zh: '错误 #1009（空对象引用）'},
    {en: 'Error #1010', zh: '错误 #1010（访问了未定义的属性）'},
    {en: 'Error #1502', zh: '错误 #1502（脚本执行超时）'},

    // ---- LuaJIT 运行期错误 ----
    {en: 'attempt to index a nil value', zh: '试图索引一个空值（索引对象不存在）'},
    {en: 'attempt to index upvalue', zh: '试图索引一个空的上值'},
    {en: 'attempt to call a nil value', zh: '试图调用一个空值（函数不存在或拼错了名字）'},
    {en: 'attempt to call a string value', zh: '试图把字符串当函数调用'},
    {en: 'attempt to call a table value', zh: '试图把表当函数调用'},
    {en: 'attempt to call a number value', zh: '试图把数字当函数调用'},
    {en: 'attempt to perform arithmetic on a nil value', zh: '对空值做算术运算'},
    {en: 'attempt to perform arithmetic on a table value', zh: '对表做算术运算'},
    {en: 'attempt to concatenate a nil value', zh: '拼接了一个空值'},
    {en: 'attempt to compare nil with', zh: '把空值和其它值做了比较'},
    {en: 'attempt to compare', zh: '比较了两个不可比较的值'},
    {en: 'bad argument', zh: '参数类型不对'},
    {en: 'unexpected symbol near', zh: '语法错误：意外的符号'},
    {en: 'unexpected end of file', zh: '语法错误：文件意外结束（少写了 end 或括号）'},
    {en: 'unfinished string', zh: '语法错误：字符串没有闭合'},
    {en: 'malformed number', zh: '语法错误：数字格式不对'},
    {en: 'too many syntax levels', zh: '语法嵌套层级过深'},
    {en: 'table index is nil', zh: '表的键是空值'},
    {en: 'table index is NaN', zh: '表的键是 NaN'},
    {en: 'invalid order function for sorting', zh: '排序比较函数不合法'},

    // ---- Polymod / 模组 ----（句式取自 polymod 库里的原文，改了措辞就对不上）
    {en: 'Could not find mod metadata file', zh: '找不到模组的元数据文件'},
    {en: 'Could not find mod icon file', zh: '找不到模组的图标文件'},
    {en: 'Could not find mod directory', zh: '找不到模组目录'},
    {en: 'Could not find mod with ID', zh: '找不到这个 ID 的模组'},
    {en: 'Error parsing mod metadata file', zh: '模组元数据文件解析失败'},
    {en: 'Error parsing mod version from metadata', zh: '模组版本号解析失败'},
    {en: 'Error parsing API version from metadata', zh: '模组 API 版本号解析失败'},
    {en: 'Failed to load mod', zh: '模组加载失败'},
    {en: 'Circular dependency detected between mods', zh: '模组之间循环依赖'},
    {en: 'Could not load script', zh: '无法运行脚本'},
    {en: 'Error while parsing script', zh: '脚本解析失败'},
    {en: 'Error while loading script', zh: '脚本加载失败'},
    {en: 'Could not import', zh: '无法导入'},
    {en: 'does not exist.', zh: '不存在。'},
    {en: 'Could not find asset', zh: '找不到资源文件'}
  ];

  /**
   * 带参数的整句：这些句子中间夹着模组名 / 版本号 / 路径，只能按正则整句换，
   * 才能把中文说顺（`依赖的模组 "X" 版本为 "1.0"，但要求 "2.0"。`）。
   * `zh` 里用 `$1` `$2` 引捕获组。
   */
  static final REGEXES:Array<RegexPhrase> = [
    {
      en: ~/Dependency "([^"]*)" has version "([^"]*)" but requires "([^"]*)"\.?/,
      zh: '依赖的模组 "$1" 版本为 "$2"，但要求 "$3"。'
    },
    {
      en: ~/Dependency "([^"]*)" not found\.?/,
      zh: '依赖的模组 "$1" 没有找到。'
    },
    {
      en: ~/Circular dependency detected between mods: ?(.*)/,
      zh: '模组之间循环依赖：$1'
    }
  ];

  /**
   * 把一段报错文本中文化。
   *
   * 顺序：先按 {@link REGEXES} 整句换（带参数的长句），再按 {@link PHRASES} 做子串替换。
   * 反过来会让子串先把句子拆散，正则就匹配不上了。
   *
   * @param message 原始报错（可能为 null / 空串）。
   * @return 中文化后的文本；不含已知句式时原样返回。
   */
  public static function localize(message:Null<String>):String
  {
    if (message == null) return '';
    if (message.length == 0) return '';

    var out:String = message;

    for (rule in REGEXES)
    {
      // 这些句子一定以英文结尾，换完就是中文，不存在「再匹配自己」的问题。
      if (rule.en.match(out)) out = rule.en.replace(out, rule.zh);
    }

    for (phrase in PHRASES)
    {
      out = replaceIgnoreCase(out, phrase.en, phrase.zh + '（' + phrase.en + '）');
    }

    return out;
  }

  /**
   * 中文 + 保留原文的一行摘要，用在弹窗标题下第一行。
   *
   * 与 {@link localize} 的区别：这里**不**逐句替换，而是把整段原文附在后面。
   * 崩溃弹窗要短，玩家只需要一句「发生了什么」，细节让崩溃日志去承载。
   */
  public static function summarize(message:Null<String>):String
  {
    if (message == null || StringTools.trim(message).length == 0) return '发生了未知错误。';

    final firstLine:String = StringTools.trim(message).split('\n')[0];
    final localized:String = localize(firstLine);

    // 已经替换过（说明认识的句式）就不再附原文，避免弹窗里同一句英文出现两遍。
    return localized == firstLine ? localized + '\n\n原始信息：' + firstLine : localized;
  }

  /**
   * 大小写不敏感的「全部替换」。
   *
   * 不用 `StringTools.replace`（区分大小写，hxcpp 是 `Null Object Reference`、
   * 有的库写 `null object reference`），也不用 `EReg.replace`（只换第一处）。
   * 这里自己扫一遍：命中就切掉、拼中文，剩下的尾巴继续扫。
   *
   * ★ 替换结果里**带着英文原文**（`空对象引用（Null Object Reference）`），所以不能对
   * 「已经拼好的结果」再扫 —— 那会把刚塞进去的原文再翻一次，括号套括号。做法是每轮都把
   * 已处理部分剪掉，只扫尾巴；另外如果命中位置紧跟在 `（` 后面（说明这是别人已经翻好的），
   * 就原样保留，`localize()` 被调用两次也不会叠加。
   *
   * @param input 待处理文本。
   * @param find  要查找的英文句式。
   * @param repl  替换成的中文。
   */
  static function replaceIgnoreCase(input:String, find:String, repl:String):String
  {
    if (input.length == 0 || find.length == 0) return input;

    // 快路径：连忽略大小写都找不到就直接返回，省掉 EReg 的构造。
    if (input.toLowerCase().indexOf(find.toLowerCase()) < 0) return input;

    final pattern:EReg = new EReg(EReg.escape(find), 'i');
    final buffer:StringBuf = new StringBuf();

    var rest:String = input;
    var guard:Int = 0;

    while (guard++ < 32 && pattern.match(rest))
    {
      final match = pattern.matchedPos();
      final head:String = rest.substr(0, match.pos);

      buffer.add(head);

      if (head.length > 0 && head.charAt(head.length - 1) == '（')
      {
        // 前面紧挨中文括号 ⇒ 这处已经是「中文（英文）」里的原文，保持不动。
        buffer.add(rest.substr(match.pos, match.len));
      }
      else
      {
        buffer.add(repl);
      }

      rest = rest.substr(match.pos + match.len);
    }

    buffer.add(rest);

    return buffer.toString();
  }
}

/**
 * 一条中英对照（子串级）。
 */
private typedef Phrase =
{
  /** 运行时 / 第三方库的原句。 */
  var en:String;

  /** 中文说法。 */
  var zh:String;
}

/**
 * 一条整句规则（正则级），`zh` 里可用 `$1` 引用捕获组。
 */
private typedef RegexPhrase =
{
  /** 匹配整句的正则。 */
  var en:EReg;

  /** 中文说法，可带捕获组引用。 */
  var zh:String;
}
