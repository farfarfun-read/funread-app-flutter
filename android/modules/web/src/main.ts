import { createApp } from 'vue'
import App from './App.vue'
import router from '@/router'
import store from '@/store'
import 'element-plus/theme-chalk/dark/css-vars.css'
import '@/assets/tokens.css'

createApp(App).use(store).use(router).mount('#app')
// 统一同步 Element Plus 与全局深色模式
const bookStore = useBookStore()
const savedDark = localStorage.getItem('funread_web_dark')
if (savedDark === '1') {
  bookStore.config.theme = 6
}
watch(
  () => bookStore.isNight,
  isNight => {
    document.documentElement.classList.toggle('dark', isNight)
    localStorage.setItem('funread_web_dark', isNight ? '1' : '0')
  },
  { immediate: true },
)

window.addEventListener('vite:preloadError', event => {
  event.preventDefault()
})
