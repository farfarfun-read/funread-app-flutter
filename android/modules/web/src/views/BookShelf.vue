<template>
  <div :class="{ 'index-wrapper': true, night: isNight, day: !isNight }">
    <div class="navigation-wrapper">
      <div class="navigation-title-wrapper">
        <div class="brand-row">
          <div class="navigation-title">趣读</div>
          <el-button
            class="theme-toggle-btn"
            circle
            size="small"
            :icon="isNight ? Sunny : Moon"
            :title="isNight ? '切换浅色模式' : '切换深色模式'"
            @click="store.toggleNight()"
          />
        </div>
        <div class="navigation-sub-title">书香随行 · FunRead</div>
      </div>
      <div class="search-wrapper">
        <el-input
          placeholder="搜索书籍，在线书籍自动加入书架"
          v-model="searchWord"
          class="search-input"
          :prefix-icon="SearchIcon"
          @keyup.enter="searchBook"
        >
        </el-input>
      </div>
      <div class="bottom-wrapper">
        <div class="recent-wrapper">
          <div class="recent-title">最近阅读</div>
          <div class="reading-recent">
            <el-tag
              :type="
                readingRecent.name == '尚无阅读记录' ? 'warning' : 'primary'
              "
              class="recent-book"
              size="large"
              @click="
                toDetail(
                  readingRecent.bookUrl,
                  readingRecent.name,
                  readingRecent.author,
                  readingRecent.chapterIndex,
                  readingRecent.chapterPos,
                  readingRecent.isSeachBook,
                  true,
                )
              "
              :class="{ 'no-point': readingRecent.bookUrl == '' }"
            >
              {{ readingRecent.name }}
            </el-tag>
          </div>
        </div>
        <div class="setting-wrapper">
          <div class="setting-title">基本设定</div>
          <div class="setting-item">
            <el-tag
              :type="connectType"
              size="large"
              class="setting-connect"
              :class="{ 'no-point': newConnect }"
              @click="setFunReadRemoteUrl"
            >
              {{ connectStatus }}
            </el-tag>
          </div>
        </div>
      </div>
      <div class="bottom-icons">
        <a
          class="bottom-icon"
          href="https://github.com/farfarfun-read/funread-app"
          target="_blank"
          rel="noopener noreferrer"
          aria-label="FunRead GitHub"
          title="GitHub"
        >
          <svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true">
            <path d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.53 1.032 1.53 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0 1 12 6.844a9.59 9.59 0 0 1 2.504.337c1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.02 10.02 0 0 0 22 12.017C22 6.484 17.522 2 12 2Z" />
          </svg>
        </a>
        <router-link class="nav-chip" to="/bookSource">书源管理</router-link>
        <router-link class="nav-chip" to="/rssSource">订阅源</router-link>
      </div>
    </div>
    <div class="shelf-wrapper" ref="shelfWrapper">
      <book-items
        :books="books"
        @bookClick="handleBookClick"
        :isSearch="isSearching"
      ></book-items>
    </div>
  </div>
</template>

<script setup lang="ts">
import '@/assets/bookshelf.css'
import { useBookStore } from '@/store'
import { useLoading } from '@/hooks/loading'
import { Moon, Search as SearchIcon, Sunny } from '@element-plus/icons-vue'
import { baseURL_localStorage_key } from '@/api/axios'
import API, {
  funread_http_entry_point,
  parseFunReadHttpUrlWithDefault,
  setApiEntryPoint,
} from '@api'
import { validatorHttpUrl } from '@/utils/utils'
import type { Book, SeachBook } from '@/book'
import type { webReadConfig } from '@/web'

const store = useBookStore()
const isNight = computed(() => store.isNight)

/** shortcuts of `store.setConfig` */
const applyReadConfig = (config?: webReadConfig) => {
  try {
    if (config !== undefined) store.setConfig(config)
  } catch {
    ElMessage.info('阅读界面配置解析错误')
  }
}

const readingRecent = ref<typeof store.readingBook>({
  name: '尚无阅读记录',
  author: '',
  bookUrl: '',
  chapterIndex: 0,
  chapterPos: 0,
  isSeachBook: false,
})

const shelfWrapper = ref<HTMLElement>()
//const shelfWrapper = useTemplateRef<HTMLElement>("shelfWrapper")
const { showLoading, closeLoading, loadingWrapper, isLoading } = useLoading(
  shelfWrapper,
  '正在获取书籍信息',
)

// 书架书籍和在线书籍搜索
const books = shallowRef<Book[] | SeachBook[]>([])
const shelf = computed(() => store.shelf)
const searchWord = ref('')
const isSearching = ref(false)
watchEffect(() => {
  if (isSearching.value && searchWord.value != '') return
  isSearching.value = false
  books.value = []
  if (searchWord.value == '') {
    books.value = shelf.value
    return
  }
  books.value = shelf.value.filter(book => {
    return (
      book.name.includes(searchWord.value) ||
      book.author.includes(searchWord.value)
    )
  })
})
//搜索在线书籍
const searchBook = () => {
  if (searchWord.value == '') return
  books.value = []
  store.clearSearchBooks()
  showLoading()
  isSearching.value = true
  API.search(
    searchWord.value,
    searcBooks => {
      if (isLoading.value) {
        closeLoading()
      }
      try {
        store.setSearchBooks(searcBooks)
        books.value = store.searchBooks
        //store.searchBooks.forEach((item) => books.value.push(item));
      } catch (e) {
        ElMessage.error('后端数据错误')
        throw e
      }
    },
    () => {
      closeLoading()
      if (books.value.length == 0) {
        ElMessage.info('搜索结果为空')
      }
    },
  )
}

//连接状态
const connectionStore = useConnectionStore()
const { connectStatus, connectType, newConnect } = storeToRefs(connectionStore)

const setFunReadRemoteUrl = () => {
  ElMessageBox.prompt(
    '请输入 后端地址 ( 如：http://127.0.0.1:9527 或者通过内网穿透的地址)',
    '提示',
    {
      confirmButtonText: '确定',
      cancelButtonText: '取消',
      inputPlaceholder: funread_http_entry_point,
      inputValidator: value => validatorHttpUrl(value),
      inputErrorMessage: '输入的格式不对',
      beforeClose: (action, instance, done) => {
        if (action === 'confirm') {
          connectionStore.setNewConnect(true)
          instance.confirmButtonLoading = true
          instance.confirmButtonText = '校验中……'
          // instance.inputValue
          const url = new URL(instance.inputValue).toString()
          API.getReadConfig(url)
            .then(function (config) {
              connectionStore.setNewConnect(false)
              applyReadConfig(config)
              instance.confirmButtonLoading = false
              store.clearSearchBooks()
              setApiEntryPoint(...parseFunReadHttpUrlWithDefault(url))
              if (url === location.origin) {
                localStorage.removeItem(baseURL_localStorage_key)
              } else {
                localStorage.setItem(baseURL_localStorage_key, url)
              }
              store.loadBookShelf()
              done()
            })
            .catch(function (error) {
              connectionStore.setNewConnect(false)
              instance.confirmButtonLoading = false
              instance.confirmButtonText = '确定'
              throw error
            })
        } else {
          done()
        }
      },
    },
  )
}

const router = useRouter()
const handleBookClick = async (book: SeachBook | Book) => {
  // 判断是否为 searchBook
  const isSeachBook = 'respondTime' in book
  if (isSeachBook) {
    await API.saveBook(book)
  }
  const {
    bookUrl,
    name,
    author,
    // @ts-expect-error: descruct with default value
    durChapterIndex = 0,
    // @ts-expect-error: descruct with default value
    durChapterPos = 0,
  } = book

  toDetail(bookUrl, name, author, durChapterIndex, durChapterPos, isSeachBook)
}
const toDetail = (
  bookUrl: string,
  bookName: string,
  bookAuthor: string,
  chapterIndex: number,
  chapterPos: number,
  isSeachBook: boolean | undefined = false,
  fromReadRecentClick = false,
) => {
  if (bookName === '尚无阅读记录') return
  // 最近书籍不再书架上 自动搜索
  if (
    fromReadRecentClick &&
    shelf.value.every(book => book.bookUrl !== bookUrl)
  ) {
    searchWord.value = bookName
    searchBook()
    return
  }
  sessionStorage.setItem('bookUrl', bookUrl)
  sessionStorage.setItem('bookName', bookName)
  sessionStorage.setItem('bookAuthor', bookAuthor)
  sessionStorage.setItem('chapterIndex', String(chapterIndex))
  sessionStorage.setItem('chapterPos', String(chapterPos))
  sessionStorage.setItem('isSeachBook', String(isSeachBook))
  readingRecent.value = {
    name: bookName,
    author: bookAuthor,
    bookUrl,
    chapterIndex,
    chapterPos,
    isSeachBook,
  }
  localStorage.setItem('readingRecent', JSON.stringify(readingRecent.value))
  router.push({
    path: '/chapter',
  })
}

const loadShelf = async () => {
  await store.loadWebConfig()
  await store.saveBookProgress()
  //确保各种网络情况下同步请求先完成
  await store.loadBookShelf()
}

onMounted(() => {
  //获取最近阅读书籍
  const readingRecentStr = localStorage.getItem('readingRecent')
  if (readingRecentStr != null) {
    try {
      readingRecent.value = JSON.parse(readingRecentStr)
      if (typeof readingRecent.value.chapterIndex == 'undefined') {
        readingRecent.value.chapterIndex = 0
      }
    } catch {
      localStorage.removeItem('readingRecent')
    }
  }
  console.log('bookshelf mounted')
  loadingWrapper(loadShelf())
})
</script>

<style lang="scss" scoped>
.index-wrapper {
  height: 100%;
  width: 100%;
  display: flex;
  flex-direction: row;
  background-color: var(--fr-bg);

  .navigation-wrapper {
    width: 280px;
    min-width: 280px;
    box-sizing: border-box;
    padding: 36px 28px 24px;
    background-color: var(--fr-sidebar-bg);
    border-right: 1px solid var(--fr-border);
    display: flex;
    flex-direction: column;
    overflow-y: auto;

    .brand-row {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
    }

    .navigation-title {
      font-size: 26px;
      font-weight: 700;
      letter-spacing: 0.04em;
      font-family: var(--fr-font-serif);
      color: var(--fr-text-primary);
    }

    .navigation-sub-title {
      font-size: 13px;
      font-weight: 500;
      font-family: var(--fr-font-sans);
      margin-top: 8px;
      color: var(--fr-text-secondary);
    }

    .search-wrapper {
      .search-input {
        margin-top: 22px;

        :deep(.el-input__wrapper) {
          border-radius: 999px;
          box-shadow: 0 0 0 1px var(--fr-border) inset;
          background-color: var(--fr-surface);
        }

        :deep(.el-input__inner) {
          color: var(--fr-text-primary);
        }
      }
    }

    .bottom-wrapper {
      display: flex;
      flex-direction: column;
      flex: 1;
    }

    .recent-wrapper {
      margin-top: 28px;

      .recent-title {
        font-size: 13px;
        font-weight: 600;
        color: var(--fr-text-secondary);
        font-family: var(--fr-font-sans);
      }

      .reading-recent {
        margin: 12px 0 0;

        .recent-book {
          font-size: 13px;
          max-width: 100%;
          overflow: hidden;
          text-overflow: ellipsis;
          cursor: pointer;
        }
      }
    }

    .setting-wrapper {
      margin-top: 24px;

      .setting-title {
        font-size: 13px;
        font-weight: 600;
        color: var(--fr-text-secondary);
        font-family: var(--fr-font-sans);
      }

      .no-point {
        pointer-events: none;
      }

      .setting-connect {
        font-size: 12px;
        margin-top: 12px;
        cursor: pointer;
      }
    }

    .bottom-icons {
      margin-top: auto;
      padding-top: 24px;
      display: flex;
      flex-direction: row;
      align-items: center;
      gap: 10px;

      .bottom-icon {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        width: 34px;
        height: 34px;
        border-radius: 8px;
        color: var(--fr-text-secondary);
        transition: color 0.2s ease, background-color 0.2s ease;

        &:hover {
          color: var(--fr-accent);
          background-color: var(--fr-hover-bg);
        }
      }

      .nav-chip {
        font-size: 12px;
        font-weight: 500;
        color: var(--fr-text-secondary);
        text-decoration: none;
        padding: 5px 10px;
        border-radius: 8px;
        border: 1px solid var(--fr-border);
        transition: color 0.2s ease, border-color 0.2s ease, background-color 0.2s ease;

        &:hover {
          color: var(--fr-accent);
          border-color: var(--fr-accent);
          background-color: var(--fr-hover-bg);
        }
      }
    }
  }

  .shelf-wrapper {
    padding: 32px 36px;
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    box-sizing: border-box;
    overflow: hidden;
    background-color: var(--fr-bg);
  }
}

@media screen and (max-width: 750px) {
  .index-wrapper {
    overflow-x: hidden;
    flex-direction: column;

    .navigation-wrapper {
      padding: 18px 20px;
      width: 100%;
      min-width: 0;
      border-right: none;
      border-bottom: 1px solid var(--fr-border);
      overflow-y: visible;

      .navigation-title-wrapper {
        display: flex;
        flex-direction: column;
      }

      .bottom-wrapper {
        flex-direction: row;
        gap: 16px;
        flex: none;

        > * {
          flex: 1;
          min-width: 0;
          margin-top: 16px;

          .reading-recent,
          .setting-item {
            margin-bottom: 0;
          }
        }
      }

      .bottom-icons {
        display: none;
      }
    }

    .shelf-wrapper {
      padding: 12px 14px;
      flex: 1;
    }
  }
}
</style>
