const base = import.meta.env.BASE_URL || '/';

export function asset(path: string): string {
  const clean = path.replace(/^\/+/, '');
  return base.endsWith('/') ? `${base}${clean}` : `${base}/${clean}`;
}