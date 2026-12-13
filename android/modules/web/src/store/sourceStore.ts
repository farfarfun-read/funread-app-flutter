import { defineStore } from 'pinia'
import {
  emptyBookSource,
  emptyRssSource,
  getSourceUniqueKey,
  convertSourcesToMap,
} from '@utils/souce'
import type { BookSoure, RssSource, Source } from '@/source'

const getEmptySource = (isBook: boolean): Source =>
  JSON.parse(JSON.stringify(isBook ? emptyBookSource : emptyRssSource)) as Source

export const useSourceStore = defineStore('source', {
  state: () => {
    const initialIsBook = /bookSource/i.test(location.href)
    return {
      isBookSource: initialIsBook,
      bookSources: shallowRef([] as BookSoure[]), // 临时存放所有书源,
      rssSources: shallowRef([] as RssSource[]), // 临时存放所有订阅源
      savedSources: [] as Source[], // 批量保存到 FunRead 成功的源
      currentSource: getEmptySource(initialIsBook), // 当前编辑的源
      currentTab: localStorage.getItem('tabName') || 'editTab',
      editTabSource: {} as Source, // 生成序列化的json数据
      isDebuging: false,
    }
  },
  getters: {
    sources: (state): Source[] =>
      state.isBookSource ? state.bookSources : state.rssSources,
    sourcesMap: function (): Map<string, Source> {
      return convertSourcesToMap(this.sources)
    },
    savedSourcesMap: (state): Map<string, Source> =>
      convertSourcesToMap(state.savedSources),
    currentSourceUrl: state =>
      state.isBookSource
        ? (state.currentSource as BookSoure).bookSourceUrl
        : (state.currentSource as RssSource).sourceUrl,
    searchKey: (state): string =>
      state.isBookSource
        ? (state.currentSource as BookSoure)?.ruleSearch?.checkKeyWord || '我的'
        : '',
  },
  actions: {
    setSourceType(isBook: boolean) {
      if (this.isBookSource !== isBook) {
        this.isBookSource = isBook
        this.currentSource = getEmptySource(isBook)
        this.editTabSource = {} as Source
      }
    },
    startDebug() {
      this.currentTab = 'editDebug'
      this.isDebuging = true
    },
    debugFinish() {
      this.isDebuging = false
    },

    //拉取源后保存
    saveSources(data: Source[]) {
      if (this.isBookSource) {
        this.bookSources = markRaw(data) as BookSoure[]
      } else {
        this.rssSources = markRaw(data) as RssSource[]
      }
    },
    //批量推送
    setPushReturnSources(returnSoures: Source[]) {
      this.savedSources = returnSoures
    },
    //删除源
    deleteSources(data: Source[]) {
      const toDeleteKeys = new Set(data.map(source => getSourceUniqueKey(source)))
      const remaining = this.sources.filter(
        source => !toDeleteKeys.has(getSourceUniqueKey(source)),
      )
      this.saveSources(remaining)
    },
    //保存当前编辑源
    saveCurrentSource() {
      const source = this.currentSource,
        map = this.sourcesMap
      map.set(getSourceUniqueKey(source), JSON.parse(JSON.stringify(source)))
      this.saveSources(Array.from(map.values()))
    },
    // 更改当前编辑的源
    changeCurrentSource(source: Source) {
      this.currentSource = JSON.parse(JSON.stringify(source))
    },
    // update editTab tabName and editTab info
    changeTabName(tabName: string) {
      this.currentTab = tabName
      localStorage.setItem('tabName', tabName)
    },
    changeEditTabSource(source: Source) {
      this.editTabSource = JSON.parse(JSON.stringify(source))
    },
    editHistory(history: Source) {
      try {
        const raw = localStorage.getItem('history')
        const historyObj = raw ? JSON.parse(raw) : { new: [], old: [] }
        historyObj.new.push(history)
        if (historyObj.new.length > 50) {
          historyObj.new.shift()
        }
        if (historyObj.old.length > 50) {
          historyObj.old.shift()
        }
        localStorage.setItem('history', JSON.stringify(historyObj))
      } catch {
        localStorage.setItem(
          'history',
          JSON.stringify({ new: [history], old: [] }),
        )
      }
    },
    editHistoryUndo() {
      try {
        const raw = localStorage.getItem('history')
        if (raw) {
          const historyObj = JSON.parse(raw)
          historyObj.old.push(this.currentSource)
          if (historyObj.new.length) {
            this.currentSource = historyObj.new.pop()
          }
          localStorage.setItem('history', JSON.stringify(historyObj))
        }
      } catch {
        localStorage.removeItem('history')
      }
    },
    clearAllHistory() {
      localStorage.setItem('history', JSON.stringify({ new: [], old: [] }))
    },
    clearEdit() {
      this.editTabSource = {} as Source
      this.currentSource = getEmptySource(this.isBookSource)
    },

    // clear all source
    clearAllSource() {
      this.bookSources = []
      this.rssSources = []
      this.savedSources = []
    },
  },
})
