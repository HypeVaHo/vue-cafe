import { Router } from 'express';
import jwt from 'jsonwebtoken';
import { query, getPool, sql } from '../config/database.js';
import { authenticate } from '../middleware/auth.js';
import { exchangeCodeForToken, getVkUserInfo } from '../services/vkid.js';

const router = Router();

// VK ID OAuth (OAuth 2.1 + PKCE, публичное Web-приложение).
// Параметры PKCE (code_verifier/code_challenge/state) генерирует ФРОНТЕНД,
// а этот эндпоинт отдаёт client_id и redirect_uri для построения authorize URL.
router.get('/vk', (req, res) => {
  if (!process.env.VK_APP_ID) {
    return res.status(500).json({ error: 'VK_APP_ID не настроен' });
  }
  // redirect_uri — на ФРОНТЕНД (GitHub Pages). Не используем FRONTEND_URL,
  // т.к. он в проде localhost. Приоритет за VK_REDIRECT_URI из .env.
  const redirectUri =
    process.env.VK_REDIRECT_URI ||
    'https://hypevaho.github.io/vue-cafe/auth/callback';

  res.json({
    client_id: process.env.VK_APP_ID,
    redirect_uri: redirectUri
  });
});

// Обмен авторизационного кода VK ID на токены + создание/обновление локального пользователя.
// POST /api/auth/vk-exchange  body: { code, code_verifier, device_id, state, redirect_uri }
router.post('/vk-exchange', async (req, res) => {
  try {
    const { code, code_verifier, device_id, state, redirect_uri } = req.body;

    if (!code || !code_verifier || !device_id || !state || !redirect_uri) {
      return res.status(400).json({ error: 'code, code_verifier, device_id, state и redirect_uri обязательны' });
    }

    const clientId = process.env.VK_APP_ID;
    if (!clientId) {
      return res.status(500).json({ error: 'VK_APP_ID не настроен' });
    }

    // 1. Обмен кода на токены (PKCE)
    const tokens = await exchangeCodeForToken({
      clientId,
      code,
      codeVerifier: code_verifier,
      deviceId: device_id,
      redirectUri: redirect_uri,
      state
    });

    // 2. Получение данных пользователя
    const vkUser = await getVkUserInfo(clientId, tokens.access_token);

    const vkId = String(vkUser.user_id ?? tokens.user_id ?? '');

    // 3. Поиск/создание пользователя в БД
    const existingResult = await query(
      'SELECT * FROM users WHERE vk_id = @vkId',
      { vkId }
    );

    let user;

    if (existingResult.recordset.length > 0) {
      await query(
        'UPDATE users SET first_name = @firstName, last_name = @lastName, photo_url = @photoUrl WHERE vk_id = @vkId',
        {
          firstName: vkUser.first_name,
          lastName: vkUser.last_name,
          photoUrl: vkUser.avatar ?? null,
          vkId
        }
      );
      user = existingResult.recordset[0];
    } else {
      const pool = await getPool();
      const insertResult = await pool.request()
        .input('vkId', sql.BigInt, vkId)
        .input('firstName', sql.NVarChar, vkUser.first_name)
        .input('lastName', sql.NVarChar, vkUser.last_name)
        .input('photoUrl', sql.NVarChar, vkUser.avatar ?? null)
        .query(`
          INSERT INTO users (vk_id, first_name, last_name, photo_url)
          OUTPUT INSERTED.id, INSERTED.vk_id, INSERTED.first_name, INSERTED.last_name, INSERTED.photo_url, INSERTED.role
          VALUES (@vkId, @firstName, @lastName, @photoUrl)
        `);

      user = insertResult.recordset[0];
    }

    // 4. JWT для нашего приложения
    const token = jwt.sign(
      { userId: user.id, vkId: user.vk_id, role: user.role },
      process.env.JWT_SECRET,
      { expiresIn: '7d' }
    );

    res.json({
      token,
      user: {
        id: user.id,
        vk_id: user.vk_id,
        first_name: user.first_name,
        last_name: user.last_name,
        photo_url: user.photo_url,
        role: user.role,
        is_super_admin: !!user.is_super_admin,
        permissions: user.permissions ? JSON.parse(user.permissions) : null
      }
    });
  } catch (error) {
    console.error('VK ID exchange error:', error.response?.data || error.message);
    const detail = error.vkDescription || error.message || 'Неизвестная ошибка';
    res.status(500).json({ error: 'Ошибка авторизации через VK ID', detail });
  }
});

// Get current user
router.get('/me', authenticate, (req, res) => {
  res.json({
    id: req.user.id,
    vk_id: req.user.vk_id,
    first_name: req.user.first_name,
    last_name: req.user.last_name,
    photo_url: req.user.photo_url,
    role: req.user.role,
    is_super_admin: !!req.user.is_super_admin,
    permissions: req.user.permissions ? JSON.parse(req.user.permissions) : null
  });
});

// Logout
router.post('/logout', authenticate, (req, res) => {
  res.json({ message: 'Выход выполнен' });
});

export default router;
