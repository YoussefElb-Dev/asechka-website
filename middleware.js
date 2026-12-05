import { next } from '@vercel/functions';
import { edgeAuthorize, headersForNext } from './server/edge-auth.js';

// Run on Vercel Edge Runtime (zero Fluid Active CPU) and skip /api/* handlers
// (each /api/* function runs server/auth.js directly) plus public login/PWA shell assets.
export const config = {
  matcher: [
    '/api/session',
    '/api/logout',
    '/((?!api/|gate\\.css$|gate\\.js$|assets/favicon\\.svg$|robots\\.txt$|manifest\\.webmanifest$|sw\\.js$).*)',
  ],
};

export default async function middleware(request) {
  return await edgeAuthorize(request) || next({ headers: headersForNext(request) });
}
