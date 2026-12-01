<script setup>
import { onMounted, ref } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useAuthStore } from '../stores/authStore'
import { api } from '../api/client'

const router = useRouter()
const route = useRoute()
const auth = useAuthStore()

const error = ref(null)
const processing = ref(true)

onMounted(async () => {
  // Объявляем переменную токена явно (раньше была необъявленной — ломала build)
  let token = null

  // VK ID (OAuth 2.1 + PKCE): VK redirects с ?code=&state=&device_id=
  const code = route.query.code
  const state = route.query.state || ''
  const errorParam = route.query.error || route.query.error_description

  if (errorParam) {
    error.value = decodeURIComponent(String(errorParam))
    processing.value = false
    return
  }

  if (!code) {
    error.value = 'Код авторизации не получен от ВКонтакте'
    processing.value = false
    return
  }

  const savedState = sessionStorage.getItem('vk_state')
  const codeVerifier = sessionStorage.getItem('vk_code_verifier')
  const savedRedirectUri = sessionStorage.getItem('vk_redirect_uri')
  const savedDeviceId = localStorage.getItem('vk_device_id') || ''
  const deviceId = route.query.device_id || savedDeviceId

  if (state !== savedState) {
    error.value = 'Несовпадение state — возможно, подмена запроса'
    processing.value = false
    return
  }

  if (!codeVerifier) {
    error.value = 'Не найден code_verifier — начните авторизацию заново'
    processing.value = false
    return
  }

  try {
    const redirectUri = savedRedirectUri || (window.location.origin + window.location.pathname)
    const res = await api.vkExchange({
      code,
      code_verifier: codeVerifier,
      device_id: deviceId,
      state,
      redirect_uri: redirectUri
    })
    token = res.token
    // Сразу сохраняем и токен, и данные пользователя — UI мгновенно покажет вход
    auth.handleAuthCallback(res.token, res.user)
  } catch (err) {
    error.value = err.message || 'Ошибка авторизации'
    processing.value = false
    return
  }

  sessionStorage.removeItem('vk_state')
  sessionStorage.removeItem('vk_code_verifier')
  sessionStorage.removeItem('vk_redirect_uri')

  try {
    auth.handleAuthCallback(token)
    // force=true: только что установили новый токен — нужно обновить пользователя
    await auth.init(true)

    // Redirect based on role
    if (auth.state.user?.role === 'admin') {
      router.replace('/admin')
    } else if (auth.state.user?.role === 'baker') {
      router.replace('/baker')
    } else {
      router.replace('/account')
    }
  } catch (err) {
    error.value = err.message || 'Ошибка авторизации'
    processing.value = false
  }
})
</script>

<template>
  <div class="page-shell">
    <div class="section auth-callback">
      <div v-if="processing" class="auth-loading">
        <div class="spinner"></div>
        <p>Авторизация...</p>
      </div>
      
      <div v-else-if="error" class="auth-error">
        <h2>Ошибка авторизации</h2>
        <p>{{ error }}</p>
        <RouterLink to="/login" class="button button--primary">
          Попробовать снова
        </RouterLink>
      </div>
    </div>
  </div>
</template>

<style scoped>
.auth-callback {
  display: flex;
  justify-content: center;
  align-items: center;
  min-height: 50vh;
}

.auth-loading,
.auth-error {
  text-align: center;
}

.spinner {
  width: 48px;
  height: 48px;
  border: 4px solid #f3f3f3;
  border-top: 4px solid var(--color-accent, #d4894b);
  border-radius: 50%;
  animation: spin 1s linear infinite;
  margin: 0 auto 1rem;
}

@keyframes spin {
  0% { transform: rotate(0deg); }
  100% { transform: rotate(360deg); }
}

.auth-error h2 {
  color: #c53030;
  margin-bottom: 0.5rem;
}

.auth-error p {
  margin-bottom: 1.5rem;
  color: var(--color-text-secondary);
}
</style>
