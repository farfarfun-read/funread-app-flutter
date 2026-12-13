<template>
  <div
    :class="{
      'cata-wrapper': true,
      visible: popCataVisible,
      night: isNight,
      day: !isNight,
      mobile: miniInterface,
    }"
    :style="popupTheme"
  >
    <div class="cata-header">
      <div class="title">
        目录
        <span class="count">({{ filteredCatalog.length }}/{{ catalog.length }})</span>
      </div>
      <el-input
        v-model="filterText"
        class="cata-search"
        size="small"
        clearable
        :prefix-icon="Search"
        placeholder="筛选章节"
      />
    </div>
    <el-empty
      v-if="filteredCatalog.length === 0"
      description="未找到匹配章节"
      :image-size="64"
    />
    <virtual-list
      v-else
      class="cata-list"
      :class="{ night: isNight, day: !isNight }"
      ref="virtualListRef"
      data-key="index"
      wrap-class="data-wrapper"
      item-class="cata"
      :data-sources="virtualListdata"
      :data-component="CatalogItem"
      :estimate-size="42"
      :extra-props="{ gotoChapter, currentChapterIndex }"
    />
  </div>
</template>

<script setup lang="ts">
import VirtualList from 'vue3-virtual-scroll-list'
import { Search } from '@element-plus/icons-vue'
import settings from '../config/themeConfig'
import CatalogItem from './CatalogItem.vue'
import type { BookChapter } from '@/book'

const store = useBookStore()

const { catalog, popCataVisible, miniInterface } = storeToRefs(store)
const filterText = ref('')

//主题
const isNight = computed(() => store.isNight)
const theme = computed(() => store.theme)
const popupTheme = computed(() => {
  return {
    background: settings.themes[theme.value].popup,
  }
})

const filteredCatalog = computed(() => {
  const keyword = filterText.value.trim().toLowerCase()
  if (!keyword) return catalog.value
  return catalog.value.filter(item =>
    item.title.toLowerCase().includes(keyword),
  )
})

//虚拟列表 数据源
const virtualListdata = computed(() => {
  const catalogValue = filteredCatalog.value
  if (miniInterface.value) return catalogValue

  // pc端 virtualListIitem有2个章节
  const length = Math.ceil(catalogValue.length / 2)
  const virtualListDataSource = new Array<{
    index: number
    catas: BookChapter[]
  }>(length)

  let i = 0
  while (i < length) {
    virtualListDataSource[i] = {
      index: i,
      catas: catalogValue.slice(2 * i, 2 * i + 2),
    }
    i++
  }
  return virtualListDataSource
})

//打开目录 计算当前章节对应的虚拟列表位置
const virtualListRef = ref()
const currentChapterIndex = computed({
  get: () => store.readingBook.chapterIndex,
  set: value => (store.readingBook.chapterIndex = value),
})
const virtualListIndex = computed(() => {
  const index = filteredCatalog.value.findIndex(
    item => item.index === currentChapterIndex.value,
  )
  if (index < 0) return 0
  if (miniInterface.value) return index
  // pc端 virtualListIitem有2个章节
  return Math.floor(index / 2)
})
onUpdated(() => {
  // dom更新触发ResizeObserver，更新虚拟列表内部的sizes Map
  if (!popCataVisible.value || !virtualListRef.value) return
  virtualListRef.value.scrollToIndex(virtualListIndex.value)
})

// 点击加载对应章节内容
const emit = defineEmits(['getContent'])
const gotoChapter = (chapter: BookChapter) => {
  const chapterIndex = catalog.value.indexOf(chapter)
  currentChapterIndex.value = chapterIndex
  store.setPopCataVisible(false)
  store.setContentLoading(true)
  store.saveBookProgress()
  emit('getContent', chapterIndex)
}
</script>

<style lang="scss" scoped>
.cata-wrapper {
  padding: 20px 22px;
  box-sizing: border-box;
  display: flex;
  flex-direction: column;

  &.mobile {
    height: 100%;
    padding: 16px;
  }

  .cata-header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 14px;
    flex-shrink: 0;
  }

  .title {
    font-size: 17px;
    font-weight: 700;
    font-family: var(--fr-font-serif);
    color: #c8233a;
    white-space: nowrap;

    .count {
      font-family: var(--fr-font-sans);
      font-size: 12px;
      font-weight: 500;
      opacity: 0.75;
      margin-left: 4px;
    }
  }

  .cata-search {
    max-width: 220px;
  }

  .cata-list {
    height: min(62vh, 520px);
    overflow: auto;
  }

  &.mobile .cata-list {
    height: auto;
    flex: 1;
    min-height: 0;
  }

  :deep(.data-wrapper) {
    .cata {
      height: 42px;
      cursor: pointer;
      font-family: var(--fr-font-sans);
      font-size: 14px;
      line-height: 42px;
    }
  }

  &.night {
    color: #c8cdd3;

    .title {
      color: #ff7a8a;
    }

    :deep(.cata) {
      border-bottom: 1px solid rgba(255, 255, 255, 0.08);
    }
  }

  &.day {
    color: #1f2329;

    :deep(.cata) {
      border-bottom: 1px solid rgba(0, 0, 0, 0.07);
    }
  }
}
</style>
