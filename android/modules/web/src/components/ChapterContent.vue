<template>
  <div
    class="title"
    data-chapterpos="0"
    ref="titleRef"
    :style="{ fontFamily, fontSize: titleFontSize }"
  >
    {{ title }}
  </div>
  <div
    v-for="(para, index) in contents"
    :key="index"
    ref="paragraphRef"
    :data-chapterpos="chapterPos[index]"
  >
    <img
      class="full"
      v-if="/^\s*<img[^>]*src[^>]+>$/.test(String(para))"
      :src="getImageSrc(para)"
      @error.once="proxyImage"
      loading="lazy"
    />
    <p v-else :style="{ fontFamily, fontSize }">
      <template
        v-for="(segment, segIndex) in parseParagraphSegments(para)"
        :key="segIndex"
      >
        <img
          v-if="segment.type === 'img'"
          :src="segment.src"
          @error.once="proxyImage"
          loading="lazy"
        />
        <template v-else>{{ segment.text }}</template>
      </template>
    </p>
  </div>
</template>

<script setup lang="ts">
import { isFunReadUrl } from '@/utils/utils'
import API from '@api'
import jump from '@/plugins/jump'
import type { webReadConfig } from '@/web'

const store = useBookStore()
const readWidth = computed(() => store.config.readWidth)
const _fontSize = computed(() => store.config.fontSize)
const titleFontSize = computed(() => Math.round(store.config.fontSize * 1.35) + 'px')
const bookUrl = computed(() => store.readingBook.bookUrl)

const props = defineProps<{
  chapterIndex: number
  contents: Array<string>
  title: string
  spacing: webReadConfig['spacing']
  fontFamily: string
  fontSize: string
}>()

const imgPattern = /<img[^>]*src=['"]([^'"]*(?:['"][^>]+\})?)['"][^>]*>/g

type ParagraphSegment =
  | { type: 'text'; text: string }
  | { type: 'img'; src: string }

const sanitizeImageUrl = (rawSrc: string): string => {
  const trimmed = rawSrc.trim()
  if (/^\s*(javascript|vbscript|data:text\/html):/i.test(trimmed)) {
    return ''
  }
  if (isFunReadUrl(trimmed)) {
    return API.getProxyImageUrl(bookUrl.value, trimmed, _fontSize.value * 2)
  }
  return trimmed
}

const parseParagraphSegments = (content: string): ParagraphSegment[] => {
  const segments: ParagraphSegment[] = []
  const text = String(content)
  const regex = new RegExp(imgPattern.source, 'g')
  let lastIndex = 0
  let match: RegExpExecArray | null
  while ((match = regex.exec(text)) !== null) {
    if (match.index > lastIndex) {
      segments.push({ type: 'text', text: text.slice(lastIndex, match.index) })
    }
    const safeSrc = sanitizeImageUrl(match[1] ?? '')
    if (safeSrc) {
      segments.push({ type: 'img', src: safeSrc })
    }
    lastIndex = regex.lastIndex
  }
  if (lastIndex < text.length) {
    segments.push({ type: 'text', text: text.slice(lastIndex) })
  }
  return segments
}

const getImageSrc = (content: string) => {
  const singleImgPattern = /<img[^>]*src=['"]([^'"]*(?:['"][^>]+\})?)['"][^>]*>/
  const src = content.match(singleImgPattern)?.[1] ?? ''
  if (/^\s*(javascript|vbscript|data:text\/html):/i.test(src)) return ''
  if (isFunReadUrl(src))
    return API.getProxyImageUrl(bookUrl.value, src, readWidth.value)
  return src
}
const proxyImage = (event: Event) => {
  const img = event.target as HTMLImageElement | null
  const src = img?.getAttribute('src')
  if (!img || !src) return
  const proxySrc = API.getProxyImageUrl(bookUrl.value, src, readWidth.value)
  if (proxySrc !== src) {
    img.src = proxySrc
  }
}

const calculateWordCount = (paragraph: string) => {
  //内嵌图片文字为1
  const imagePlaceHolder = ' '
  return paragraph.replace(imgPattern, imagePlaceHolder).length
}
const chapterPos = computed(() => {
  let pos = -1
  return Array.from(props.contents, content => {
    pos += calculateWordCount(content) + 1 //计算上一段的换行符
    return pos
  })
})

const titleRef = ref<HTMLElement>()
const paragraphRef = ref<HTMLParagraphElement[]>()
const scrollToReadedLength = (length: number) => {
  if (length === 0) return
  const paragraphIndex = chapterPos.value.findIndex(
    wordCount => wordCount >= length,
  )
  if (paragraphIndex === -1) return
  nextTick(() => {
    jump(paragraphRef.value![paragraphIndex], {
      duration: 0,
    })
  })
}
defineExpose({
  scrollToReadedLength,
})
let intersectionObserver: IntersectionObserver | null = null
const emit = defineEmits(['readedLengthChange'])
onMounted(() => {
  intersectionObserver = new IntersectionObserver(
    entries => {
      for (const { target, isIntersecting } of entries) {
        if (isIntersecting) {
          emit(
            'readedLengthChange',
            props.chapterIndex,
            parseInt((target as HTMLElement).dataset.chapterpos as string),
          )
        }
      }
    },
    {
      rootMargin: `0px 0px -${window.innerHeight - 24}px 0px`,
    },
  )
  intersectionObserver.observe(titleRef.value!)
  paragraphRef.value!.forEach(element => {
    intersectionObserver!.observe(element)
  })
})

onUnmounted(() => {
  intersectionObserver?.disconnect()
  intersectionObserver = null
})
</script>

<style lang="scss" scoped>
.title {
  margin-bottom: 1.75em;
  font-weight: 700;
  line-height: 1.4;
}

p {
  display: block;
  word-wrap: break-word;
  text-align: justify;
  text-justify: inter-ideograph;
  letter-spacing: calc(v-bind('props.spacing.letter') * 1em);
  line-height: calc(1 + v-bind('props.spacing.line'));
  margin: calc(v-bind('props.spacing.paragraph') * 1em) 0;

  :deep(img) {
    height: 1em;
    vertical-align: middle;
  }
}

.full {
  display: block;
  max-width: 100%;
  max-height: 85vh;
  width: auto;
  height: auto;
  object-fit: contain;
  border-radius: 8px;
  margin: 1.2em auto;
}
</style>
