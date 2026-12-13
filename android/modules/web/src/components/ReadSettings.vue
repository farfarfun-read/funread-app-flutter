<template>
  <div
    class="settings-wrapper"
    :style="popupTheme"
    :class="{ night: isNight, day: !isNight }"
  >
    <div class="settings-title">设置</div>
    <div class="setting-list">
      <ul>
        <li class="theme-list">
          <i>阅读主题</i>
          <span
            class="theme-item"
            v-for="(themeColor, index) in themeColors"
            :key="index"
            :style="themeColor"
            ref="themes"
            @click="setTheme(index)"
            :class="{ selected: theme == index }"
            ><em v-if="index < 6" class="iconfont">&#58980;</em
            ><em v-else class="moon-icon">{{ moonIcon }}</em></span
          >
        </li>
        <li class="font-list">
          <i>正文字体</i>
          <span
            class="font-item"
            v-for="(font, index) in fonts"
            :key="index"
            :class="{ selected: selectedFont == index }"
            @click="setFont(index)"
            >{{ font }}</span
          >
        </li>
        <li class="font-list">
          <i>自定字体</i>
          <el-tooltip effect="dark" content="自定义的字体名称" placement="top">
            <input
              type="text"
              class="font-item font-item-input"
              v-model="customFontName"
              placeholder="请输入自定义的字体名称"
            />
          </el-tooltip>

          <el-popover
            placement="top"
            width="270"
            trigger="click"
            v-model:visible="customFontSavePopVisible"
          >
            <p>
              已经安装在您的设备上的字体请确认输入的字体名称完整无误，或者从网络下载字体。
            </p>
            <div style="text-align: right; margin: 0">
              <el-button
                size="small"
                plain
                @click="customFontSavePopVisible = false"
                >取消</el-button
              >
              <el-button type="primary" size="small" @click="setCustomFont()"
                >确定</el-button
              >
              <el-button type="primary" size="small" @click="loadFontFromURL()"
                >网络下载</el-button
              >
            </div>
            <template #reference>
              <span type="text" class="font-item">保存</span>
            </template>
          </el-popover>
        </li>
        <li class="font-size">
          <i>字体大小</i>
          <div class="resize">
            <span class="less" @click="lessFontSize"
              ><em class="iconfont">&#58966;</em></span
            ><b></b> <span class="lang">{{ fontSize }}</span
            ><b></b>
            <span class="more" @click="moreFontSize"
              ><em class="iconfont">&#58976;</em></span
            >
          </div>
        </li>
        <li class="letter-spacing">
          <i>字距</i>
          <div class="resize">
            <span class="less" @click="lessLetterSpacing"
              ><em class="iconfont">&#58966;</em></span
            ><b></b> <span class="lang">{{ spacing.letter.toFixed(2) }}</span
            ><b></b>
            <span class="more" @click="moreLetterSpacing"
              ><em class="iconfont">&#58976;</em></span
            >
          </div>
        </li>
        <li class="line-spacing">
          <i>行距</i>
          <div class="resize">
            <span class="less" @click="lessLineSpacing"
              ><em class="iconfont">&#58966;</em></span
            ><b></b> <span class="lang">{{ spacing.line.toFixed(1) }}</span
            ><b></b>
            <span class="more" @click="moreLineSpacing"
              ><em class="iconfont">&#58976;</em></span
            >
          </div>
        </li>
        <li class="paragraph-spacing">
          <i>段距</i>
          <div class="resize">
            <span class="less" @click="lessParagraphSpacing"
              ><em class="iconfont">&#58966;</em></span
            ><b></b>
            <span class="lang">{{ spacing.paragraph.toFixed(1) }}</span
            ><b></b>
            <span class="more" @click="moreParagraphSpacing"
              ><em class="iconfont">&#58976;</em></span
            >
          </div>
        </li>
        <li class="read-width" v-if="!store.miniInterface">
          <i>页面宽度</i>
          <div class="resize">
            <span class="less" @click="lessReadWidth"
              ><em class="iconfont">&#58965;</em></span
            ><b></b> <span class="lang">{{ readWidth }}</span
            ><b></b>
            <span class="more" @click="moreReadWidth"
              ><em class="iconfont">&#58975;</em></span
            >
          </div>
        </li>
        <li class="paragraph-spacing">
          <i>翻页速度</i>
          <div class="resize">
            <span class="less" @click="lessJumpDuration">
              <em class="iconfont">&#xe625;</em>
            </span>
            <b></b> <span class="lang">{{ jumpDuration }}</span
            ><b></b>
            <span class="more" @click="moreJumpDuration"
              ><em class="iconfont">&#xe626;</em></span
            >
          </div>
        </li>
        <li class="infinite-loading">
          <i>无限加载</i>
          <span
            class="infinite-loading-item"
            :key="0"
            :class="{ selected: infiniteLoading == false }"
            @click="setInfiniteLoading(false)"
            >关闭</span
          >
          <span
            class="infinite-loading-item"
            :key="1"
            :class="{ selected: infiniteLoading == true }"
            @click="setInfiniteLoading(true)"
            >开启</span
          >
        </li>
      </ul>
    </div>
  </div>
</template>

<script setup lang="ts">
import '../assets/fonts/iconfont.css'
import settings from '../config/themeConfig'
import API from '@api'
import { useDebounceFn } from '@vueuse/shared'

const store = useBookStore()
const saveConfigDebounce = useDebounceFn(
  () => API.saveReadConfig(store.config),
  500,
)
//阅读界面设置改变时保存同步配置
watch(
  () => store.config,
  () => {
    saveConfigDebounce()
  },
  {
    deep: 2, //深度为2
  },
)

//主题颜色
const theme = computed(() => store.theme)
const isNight = computed(() => store.isNight)
const moonIcon = computed(() => (theme.value == 6 ? '' : ''))
const themeColors = [
  {
    background: 'rgba(250, 245, 235, 0.8)',
  },
  {
    background: 'rgba(245, 234, 204, 0.8)',
  },
  {
    background: 'rgba(230, 242, 230, 0.8)',
  },
  {
    background: 'rgba(228, 241, 245, 0.8)',
  },
  {
    background: 'rgba(245, 228, 228, 0.8)',
  },
  {
    background: 'rgba(224, 224, 224, 0.8)',
  },
  {
    background: 'rgba(0, 0, 0, 0.5)',
  },
]
const popupTheme = computed(() => {
  return {
    background: settings.themes[theme.value].popup,
  }
})
const setTheme = (theme: number) => {
  store.config.theme = theme
}

//预置字体
const fonts = ref(['雅黑', '宋体', '楷书'])
const setFont = (font: number) => {
  store.config.font = font
}
const selectedFont = computed(() => {
  return store.config.font
})
//自定义字体
const customFontName = ref(store.config.customFontName)
const customFontSavePopVisible = ref(false)
const setCustomFont = () => {
  customFontSavePopVisible.value = false
  store.config.font = -1
  store.config.customFontName = customFontName.value
}
// 加载网络字体
const loadFontFromURL = () => {
  customFontSavePopVisible.value = false
  ElMessageBox.prompt('请输入 字体网络链接', '提示', {
    confirmButtonText: '确定',
    cancelButtonText: '取消',
    inputPattern: /^https?:.+$/,
    inputErrorMessage: 'url 形式不正确',
    beforeClose: (action, instance, done) => {
      if (action === 'confirm') {
        instance.confirmButtonLoading = true
        instance.confirmButtonText = '下载中……'
        // instance.inputValue
        const url = instance.inputValue
        if (typeof FontFace !== 'function') {
          ElMessage.error('浏览器不支持FontFace')
          return done()
        }
        let safeUrl: string
        try {
          const parsed = new URL(url)
          if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
            throw new Error('仅支持 http/https 链接')
          }
          safeUrl = parsed.toString().replace(/["\\]/g, '\\$&')
        } catch {
          instance.confirmButtonLoading = false
          instance.confirmButtonText = '确定'
          ElMessage.error('请输入有效的 http/https 字体链接')
          return
        }
        const fontface = new FontFace(customFontName.value, `url("${safeUrl}")`)
        fontface
          .load()
          .then(function (loadedFace) {
            document.fonts.add(loadedFace)
            instance.confirmButtonLoading = false
            ElMessage.info('字体加载成功！')
            setCustomFont()
            done()
          })
          .catch(function (error) {
            instance.confirmButtonLoading = false
            instance.confirmButtonText = '确定'
            ElMessage.error('下载失败，请检查您输入的 url')
            throw error
          })
      } else {
        done()
      }
    },
  })
}

//字体大小
const fontSize = computed(() => {
  return store.config.fontSize
})
const moreFontSize = () => {
  if (store.config.fontSize < 48) store.config.fontSize += 2
}
const lessFontSize = () => {
  if (store.config.fontSize > 12) store.config.fontSize -= 2
}

//字 行 段落间距
const spacing = computed(() => {
  return store.config.spacing
})
const round2 = (v: number) => Math.round(v * 100) / 100
const lessLetterSpacing = () => {
  store.config.spacing.letter = Math.max(
    0,
    round2(store.config.spacing.letter - 0.01),
  )
}
const moreLetterSpacing = () => {
  store.config.spacing.letter = Math.min(
    1,
    round2(store.config.spacing.letter + 0.01),
  )
}
const lessLineSpacing = () => {
  store.config.spacing.line = Math.max(
    0.4,
    round2(store.config.spacing.line - 0.1),
  )
}
const moreLineSpacing = () => {
  store.config.spacing.line = Math.min(
    2.0,
    round2(store.config.spacing.line + 0.1),
  )
}
const lessParagraphSpacing = () => {
  store.config.spacing.paragraph = Math.max(
    0,
    round2(store.config.spacing.paragraph - 0.1),
  )
}
const moreParagraphSpacing = () => {
  store.config.spacing.paragraph = Math.min(
    3,
    round2(store.config.spacing.paragraph + 0.1),
  )
}

//页面宽度
const readWidth = computed(() => {
  return store.config.readWidth
})
const moreReadWidth = () => {
  // 此时会截断页面
  if (store.config.readWidth + 80 + 2 * 68 > window.innerWidth) return
  store.config.readWidth += 80
}
const lessReadWidth = () => {
  if (store.config.readWidth > 640) store.config.readWidth -= 80
}

//翻页速度
const jumpDuration = computed(() => {
  return store.config.jumpDuration
})
const moreJumpDuration = () => {
  store.config.jumpDuration += 100
}
const lessJumpDuration = () => {
  if (store.config.jumpDuration === 0) return
  store.config.jumpDuration -= 100
}

//无限加载
const infiniteLoading = computed(() => {
  return store.config.infiniteLoading
})
const setInfiniteLoading = (loading: boolean) => {
  store.config.infiniteLoading = loading
}
</script>

<style lang="scss" scoped>
:deep(.iconfont) {
  font-family: iconfont;
  font-style: normal;
}

:deep(.moon-icon) {
  font-family: iconfont;
  font-style: normal;
}

.settings-wrapper {
  user-select: none;
  box-sizing: border-box;
  text-align: left;
  padding: 24px 20px;
  background: #fbf8f1;

  .settings-title {
    font-size: 18px;
    line-height: 24px;
    margin-bottom: 20px;
    font-family: var(--fr-font-serif);
    font-weight: 700;
  }

  .setting-list {
    max-height: calc(70vh - 50px);
    overflow-y: auto;
    padding-right: 4px;

    ul {
      list-style: none outside none;
      margin: 0;
      padding: 0;

      li {
        list-style: none outside none;
        display: flex;
        align-items: center;
        flex-wrap: wrap;
        gap: 8px 0;

        i {
          font-style: normal;
          font-family: var(--fr-font-sans);
          font-size: 13px;
          line-height: 18px;
          display: inline-block;
          min-width: 58px;
          margin-right: 12px;
          color: #555962;
        }

        .theme-item {
          line-height: 32px;
          width: 34px;
          height: 34px;
          margin-right: 12px;
          border-radius: 100%;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          cursor: pointer;
          box-sizing: border-box;
          transition: transform 0.15s ease, border-color 0.15s ease;

          &:hover {
            transform: scale(1.06);
          }

          .iconfont {
            display: none;
          }
        }

        .selected {
          color: #c8233a;

          .iconfont {
            display: inline;
          }
        }
      }

      .font-list,
      .infinite-loading {
        margin-top: 18px;

        .font-item,
        .infinite-loading-item {
          min-width: 72px;
          height: 34px;
          padding: 0 12px;
          box-sizing: border-box;
          cursor: pointer;
          margin-right: 10px;
          border-radius: 6px;
          text-align: center;
          display: inline-flex;
          align-items: center;
          justify-content: center;
          font-family: var(--fr-font-sans);
          font-size: 13px;
          transition: border-color 0.15s ease, color 0.15s ease;
        }
        .font-item-input {
          width: 176px;
          max-width: 100%;
          color: inherit;
          text-align: left;
          outline: none;
        }
        .selected {
          color: #c8233a;
          border: 1px solid #c8233a;
          font-weight: 600;
        }

        .font-item:hover,
        .infinite-loading-item:hover {
          border-color: #c8233a;
          color: #c8233a;
        }
      }

      .font-size,
      .read-width,
      .letter-spacing,
      .line-spacing,
      .paragraph-spacing {
        margin-top: 18px;

        .resize {
          display: inline-flex;
          align-items: center;
          width: 100%;
          max-width: 274px;
          height: 36px;
          border-radius: 8px;
          box-sizing: border-box;

          span {
            flex: 1;
            height: 36px;
            line-height: 36px;
            display: inline-flex;
            align-items: center;
            justify-content: center;
            cursor: pointer;
            text-align: center;

            em {
              font-style: normal;
            }
          }

          .less:hover,
          .more:hover {
            color: #c8233a;
          }

          .lang {
            color: #4b5059;
            font-weight: 600;
            font-size: 14px;
            font-family: var(--fr-font-sans);
            font-variant-numeric: tabular-nums;
            cursor: default;
          }

          b {
            display: inline-block;
            height: 18px;
          }
        }
      }
    }
  }
}

.night {
  color: #c8cdd3;

  .setting-list ul li i {
    color: #9ca3af;
  }

  .setting-list ul .font-size .resize .lang,
  .setting-list ul .read-width .resize .lang,
  .setting-list ul .letter-spacing .resize .lang,
  .setting-list ul .line-spacing .resize .lang,
  .setting-list ul .paragraph-spacing .resize .lang {
    color: #c8cdd3;
  }

  :deep(.theme-item) {
    border: 1px solid #4b5262;
  }

  :deep(.selected) {
    border: 1.5px solid #ff6b81;
    color: #ff7a8a;
  }

  :deep(.moon-icon) {
    color: #ff7a8a;
  }

  :deep(.font-list),
  .infinite-loading {
    .font-item,
    .infinite-loading-item {
      border: 1px solid #4b5262;
      background: rgba(255, 255, 255, 0.06);
      color: #d6dbe2;
    }

    .font-item.selected,
    .infinite-loading-item.selected {
      border-color: #ff6b81;
      color: #ff7a8a;
    }
  }

  :deep(.resize) {
    border: 1px solid #4b5262;
    background: rgba(255, 255, 255, 0.06);

    b {
      border-right: 1px solid #4b5262;
    }
  }
}

.day {
  color: #1f2329;

  :deep(.theme-item) {
    border: 1px solid rgba(0, 0, 0, 0.14);
  }

  :deep(.selected) {
    border: 1.5px solid #c8233a;
  }

  :deep(.moon-icon) {
    display: inline;
    color: #f3f4f6;
  }

  :deep(.font-list),
  .infinite-loading {
    .font-item,
    .infinite-loading-item {
      background: rgba(255, 255, 255, 0.7);
      border: 1px solid rgba(0, 0, 0, 0.12);
    }

    .font-item.selected,
    .infinite-loading-item.selected {
      border-color: #c8233a;
      color: #c8233a;
    }
  }

  :deep(.resize) {
    border: 1px solid rgba(0, 0, 0, 0.12);
    background: rgba(255, 255, 255, 0.7);

    b {
      border-right: 1px solid rgba(0, 0, 0, 0.1);
    }
  }
}

@media screen and (max-width: 500px) {
  .settings-wrapper {
    padding: 18px 16px;

    .setting-list ul li {
      flex-direction: column;
      align-items: flex-start;

      i {
        margin-bottom: 4px;
      }
    }
  }
}
</style>
