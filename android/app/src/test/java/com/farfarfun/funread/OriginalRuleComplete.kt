package com.farfarfun.funread

// v1.3.1 Java regex behavior is the reference for the Rust implementation.
@Suppress("RegExpRedundantEscape")
internal object OriginalRuleComplete {
    // 需要补全
    private val needComplete = Regex(
        """(?<!(@|/|^|[|%&]{2})(attr|text|ownText|textNodes|href|content|html|alt|all|value|src)(\(\))?)(?<seq>\&{2}|%%|\|{2}|$)"""
    )

    // 不能补全 存在js/json/{{xx}}的复杂情况
    private val notComplete = Regex("""^:|^##|\{\{|@js:|<js>|@Json:|\$\.""")

    // 修正从图片获取信息
    private val fixImgInfo =
        Regex("""(?<=(^|tag\.|[\+/@>~| &]))img(?<at>(\[@?.+\]|\.[-\w]+)?)[@/]+text(\(\))?(?<seq>\&{2}|%%|\|{2}|$)""")

    private val isXpath = Regex("^//|^@Xpath:")

    internal fun original(rules: String?, preRule: String?, type: Int): String? {
        if (rules.isNullOrEmpty() || rules.contains(notComplete) || preRule?.contains(notComplete) == true) {
            return rules
        }

        /** 尾部##分割的正则或由,分割的参数 */
        val tailStr: String

        /** 分割字符 */
        val splitStr: String

        /**  用于获取文字时添加的规则 */
        val textRule: String

        /**  用于获取链接时添加的规则 */
        val linkRule: String

        /**  用于获取图片时添加的规则 */
        val imgRule: String

        /**  用于获取图片alt属性时添加的规则 */
        val imgText: String

        // 分离尾部规则
        val regexSplit = rules.split("""##|,\{""".toRegex(), 2)
        val cleanedRule = regexSplit[0]
        if (regexSplit.size > 1) {
            splitStr = """##|,\{""".toRegex().find(rules)?.value ?: ""
            tailStr = splitStr + regexSplit[1]
        } else {
            tailStr = ""
        }
        if (cleanedRule.contains(isXpath)) {
            textRule = "//text()\${seq}"
            linkRule = "//@href\${seq}"
            imgRule = "//@src\${seq}"
            imgText = "img\${at}/@alt\${seq}"
        } else {
            textRule = "@text\${seq}"
            linkRule = "@href\${seq}"
            imgRule = "@src\${seq}"
            imgText = "img\${at}@alt\${seq}"
        }
        return when (type) {
            1 -> needComplete.replace(cleanedRule, textRule).replace(fixImgInfo, imgText) + tailStr
            2 -> needComplete.replace(cleanedRule, linkRule) + tailStr
            3 -> needComplete.replace(cleanedRule, imgRule) + tailStr
            else -> rules
        }
    }
}
