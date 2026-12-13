<template>
  <div class="editor-shell">
    <header class="editor-header">
      <div class="header-left">
        <router-link class="brand-link" to="/">趣读</router-link>
        <span class="divider">/</span>
        <span class="page-title">{{ isBookSource ? '书源管理' : '订阅源管理' }}</span>
        <div class="mode-switch">
          <router-link
            class="mode-tab"
            :class="{ active: isBookSource }"
            to="/bookSource"
            >书源</router-link
          >
          <router-link
            class="mode-tab"
            :class="{ active: !isBookSource }"
            to="/rssSource"
            >订阅源</router-link
          >
        </div>
      </div>
      <div class="header-right">
        <el-button
          circle
          size="small"
          :icon="bookStore.isNight ? Sunny : Moon"
          :title="bookStore.isNight ? '切换浅色模式' : '切换深色模式'"
          @click="bookStore.toggleNight()"
        />
      </div>
    </header>
    <div class="editor">
      <source-tab-form class="left" :config="config" />
      <tool-bar />
      <source-tab-tools class="right" />
    </div>
  </div>
</template>
<script setup lang="ts">
import bookSourceConfig from '@/config/bookSourceEditConfig'
import rssSourceConfig from '@/config/rssSourceEditConfig'
import '@/assets/sourceeditor.css'
import { Moon, Sunny } from '@element-plus/icons-vue'
import type { SourceConfig } from '@/config/sourceConfig'

const route = useRoute()
const sourceStore = useSourceStore()
const bookStore = useBookStore()

const isBookSource = computed(() => /bookSource/i.test(route.path))
const config = computed<SourceConfig>(() =>
  (isBookSource.value ? bookSourceConfig : rssSourceConfig) as SourceConfig,
)

watch(
  isBookSource,
  isBook => {
    sourceStore.setSourceType(isBook)
    document.title = isBook ? '书源管理' : '订阅源管理'
  },
  { immediate: true },
)
</script>
<style lang="scss" scoped>
.editor-shell {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background-color: var(--el-bg-color);
}

.editor-header {
  height: 48px;
  flex-shrink: 0;
  padding: 0 20px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  border-bottom: 1px solid var(--el-border-color-lighter);
  background-color: var(--el-bg-color);

  .header-left {
    display: flex;
    align-items: center;
    gap: 10px;
    min-width: 0;
  }

  .brand-link {
    font-family: var(--fr-font-serif);
    font-size: 17px;
    font-weight: 700;
    color: var(--fr-text-primary);
    text-decoration: none;

    &:hover {
      color: var(--el-color-primary);
    }
  }

  .divider {
    color: var(--el-text-color-placeholder);
  }

  .page-title {
    font-size: 14px;
    font-weight: 600;
    color: var(--el-text-color-primary);
  }

  .mode-switch {
    display: inline-flex;
    align-items: center;
    margin-left: 8px;
    padding: 2px;
    border-radius: 8px;
    background-color: var(--el-fill-color-light);

    .mode-tab {
      font-size: 12px;
      font-weight: 500;
      padding: 4px 10px;
      border-radius: 6px;
      color: var(--el-text-color-secondary);
      text-decoration: none;
      transition: all 0.15s ease;

      &.active {
        background-color: var(--el-bg-color);
        color: var(--el-color-primary);
        font-weight: 600;
        box-shadow: 0 1px 3px rgba(0, 0, 0, 0.08);
      }
    }
  }
}

.editor {
  display: flex;
  flex: 1;
  min-height: 0;
  overflow: hidden;
  .left {
    flex: 1;
    min-width: 0;
    margin-left: 20px;
  }
  .right {
    flex: 1;
    min-width: 0;
    width: 360px;
    margin-right: 20px;
  }
}

@media (max-width: 900px) {
  .editor-shell {
    height: auto;
    min-height: 100vh;
  }
  .editor {
    flex-direction: column;
    overflow-y: auto;
    .left,
    .right {
      width: auto;
      margin: 0 12px;
    }
  }
}
</style>
