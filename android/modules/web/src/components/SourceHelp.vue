<script setup lang="ts">
import { Link } from '@element-plus/icons-vue'
</script>
<template>
  <div class="help-container">
    <div class="help-links">
      <el-link :icon="Link" href="/help/#appHelp" target="_blank">APP帮助文档</el-link>
      <el-link :icon="Link" href="/help/#ruleHelp" target="_blank">书源制作教程</el-link>
      <el-link :icon="Link" href="/help/#jsHelp" target="_blank">js变量和函数</el-link>
      <el-link :icon="Link" href="/help/#xpathHelp" target="_blank">xpath语法教程</el-link>
      <el-link :icon="Link" href="/help/#regexHelp" target="_blank">正则表达式教程</el-link>
      <el-link :icon="Link" href="/help/#txtTocRuleHelp" target="_blank">txt目录正则说明</el-link>
      <el-link :icon="Link" href="/help/#debugHelp" target="_blank">书源调试说明</el-link>
      <el-link :icon="Link" href="/help/#httpTTSHelp" target="_blank">在线朗读规则</el-link>
      <el-link :icon="Link" href="/help/#webDavBookHelp" target="_blank">WebDav书籍简明使用教程</el-link>
      <el-link :icon="Link" href="/help/#webDavHelp" target="_blank">WebDav备份教程</el-link>
      <el-link :icon="Link" href="https://regexr-cn.com/" target="_blank">正则表达式在线验证工具</el-link>
    </div>
    <div class="regex-tips">
      <div class="tips-title">常用正则提示</div>
      <div class="tip-row"><el-text><code>^$()[]{}.?+*|</code> 这些是 Java 正则特殊符号，匹配需转义</el-text></div>
      <div class="tip-row"><el-text><code>(?s)</code> 前缀表示跨行解析</el-text></div>
      <div class="tip-row"><el-text><code>(?m)</code> 前缀表示逐行匹配</el-text></div>
      <div class="tip-row"><el-text><code>(?i)</code> 前缀表示忽略大小写</el-text></div>
    </div>
  </div>
</template>

<style lang="scss" scoped>
.help-container {
  display: flex;
  flex-direction: column;
  gap: 16px;
  padding: 6px 2px;
}

.help-links {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 8px;

  .el-link {
    padding: 4px 2px;
    font-size: 14px;
  }
}

.regex-tips {
  padding: 14px 16px;
  border-radius: 10px;
  background-color: var(--el-fill-color-light);
  border: 1px solid var(--el-border-color-lighter);
  display: flex;
  flex-direction: column;
  gap: 8px;

  .tips-title {
    font-size: 13px;
    font-weight: 600;
    color: var(--el-text-color-primary);
    margin-bottom: 2px;
  }
}
</style>
