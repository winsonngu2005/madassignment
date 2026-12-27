// Browser storage shared between the auth store and the API layers.

export const TOKEN_KEY = 'cst_admin_token';
export const USER_KEY = 'cst_admin_user';

export function authStorage(): Storage {
  return sessionStorage.getItem(TOKEN_KEY) ? sessionStorage : localStorage;
}

export function clearStoredAuth() {
  for (const storage of [localStorage, sessionStorage]) {
    storage.removeItem(TOKEN_KEY);
    storage.removeItem(USER_KEY);
  }
}
