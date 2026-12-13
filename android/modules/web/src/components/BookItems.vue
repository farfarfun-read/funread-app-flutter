<template>
  <div class="books-wrapper">
    <el-empty
      v-if="books.length === 0"
      :description="isSearch ? '未搜索到相关书籍' : '书架空空如也，试试搜索添加书籍'"
    />
    <div v-else class="wrapper">
      <div
        class="book"
        v-for="book in books"
        :key="book.bookUrl"
        @click="handleClick(book)"
      >
        <div class="cover-img">
          <img
            class="cover"
            :src="getCover(book)"
            :key="book.coverUrl"
            @error.once="proxyImage"
            :alt="book.name"
            loading="lazy"
          />
        </div>
        <div class="info">
          <div class="name">{{ book.name }}</div>
          <div class="sub">
            <div class="author">
              {{ book.author }}
            </div>
            <div class="tags" v-if="isSearch">
              <el-tag
                size="small"
                v-for="tag in book.kind?.split(',').slice(0, 2)"
                :key="tag"
              >
                {{ tag }}
              </el-tag>
            </div>
            <div class="update-info" v-if="!isSearch">
              <div class="dot">·</div>
              <div class="size">共{{ (book as Book).totalChapterNum }}章</div>
              <div class="dot">·</div>
              <div class="date">
                {{ dateFormat((book as Book).lastCheckTime) }}
              </div>
            </div>
          </div>
          <div class="intro" v-if="isSearch">{{ book.intro }}</div>

          <div class="dur-chapter" v-if="!isSearch">
            已读：{{ (book as Book).durChapterTitle }}
          </div>
          <div class="last-chapter">最新：{{ book.latestChapterTitle }}</div>
        </div>
      </div>
    </div>
  </div>
</template>
<script setup lang="ts">
import type { Book, SeachBook } from '@/book'
import { dateFormat, isFunReadUrl } from '../utils/utils'
import API from '@api'
const props = defineProps<{
  books: Array<Book | SeachBook>
  isSearch: boolean
}>()

const emit = defineEmits(['bookClick'])
const handleClick = (book: Book | SeachBook) => emit('bookClick', book)
const getCover = ({ bookUrl, coverUrl }: Book | SeachBook) => {
  if (coverUrl === undefined) return API.getProxyCoverUrl(bookUrl)
  return isFunReadUrl(coverUrl) ? API.getProxyCoverUrl(coverUrl) : coverUrl
}
const proxyImage = (evt: Event) => {
  const target = evt.target as HTMLImageElement
  target.src = API.getProxyCoverUrl(target.src)
}

const subJustify = computed(() =>
  props.isSearch ? 'space-between' : 'flex-start',
)
</script>

<style lang="scss" scoped>
.books-wrapper {
  overflow-y: auto;
  overflow-x: hidden;
  flex: 1;

  .wrapper {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(320px, 1fr));
    gap: 16px;
    padding: 4px;

    .book {
      user-select: none;
      display: flex;
      cursor: pointer;
      padding: 16px;
      width: 100%;
      box-sizing: border-box;
      flex-direction: row;
      align-items: center;
      border-radius: 12px;
      background-color: var(--fr-surface);
      border: 1px solid var(--fr-border);
      transition:
        transform 0.2s ease,
        box-shadow 0.2s ease,
        border-color 0.2s ease;

      .cover-img {
        width: 82px;
        height: 110px;
        flex-shrink: 0;

        .cover {
          width: 82px;
          height: 110px;
          object-fit: cover;
          border-radius: 6px;
          display: block;
          box-shadow: 0 4px 12px rgba(0, 0, 0, 0.14);
        }
      }

      .info {
        display: flex;
        flex-direction: column;
        justify-content: space-between;
        align-items: flex-start;
        height: 110px;
        margin-left: 16px;
        flex: 1;
        min-width: 0;
        overflow: hidden;

        .name {
          width: 100%;
          font-size: 16px;
          font-weight: 700;
          color: var(--fr-text-primary);
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }

        .sub {
          width: 100%;
          display: flex;
          flex-direction: row;
          align-items: center;
          flex-wrap: nowrap;
          justify-content: v-bind('subJustify');
          font-size: 12px;
          font-weight: 500;
          color: var(--fr-text-secondary);
          overflow: hidden;

          .author {
            overflow: hidden;
            text-overflow: ellipsis;
            white-space: nowrap;
          }

          .tags {
            flex-shrink: 0;
            :deep(.el-tag) {
              margin-left: 4px;
            }
          }

          .update-info {
            display: flex;
            flex-shrink: 0;
            .dot {
              margin: 0 5px;
            }
          }
        }

        .intro,
        .dur-chapter,
        .last-chapter {
          width: 100%;
          color: var(--fr-text-muted);
          font-size: 13px;
          font-weight: 400;
          word-wrap: break-word;
          overflow: hidden;
          text-overflow: ellipsis;
          display: -webkit-box;
          -webkit-box-orient: vertical;
          -webkit-line-clamp: 1;
          line-clamp: 1;
          text-align: left;
        }
      }
    }

    .book:hover {
      transform: translateY(-2px);
      box-shadow: var(--fr-shadow-md);
      border-color: var(--fr-accent);
    }
  }
}

.books-wrapper::-webkit-scrollbar {
  width: 6px;
}

.books-wrapper::-webkit-scrollbar-thumb {
  background-color: var(--fr-border);
  border-radius: 999px;
}

@media screen and (max-width: 750px) {
  .books-wrapper {
    .wrapper {
      display: flex;
      flex-direction: column;
      gap: 10px;
      padding: 0;

      .book {
        padding: 12px 14px;
      }
    }
  }
}
</style>
