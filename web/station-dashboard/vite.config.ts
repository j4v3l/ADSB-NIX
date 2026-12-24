import { defineConfig } from 'vite';
import { sveltekit } from '@sveltejs/kit/vite';
import adapter from '@sveltejs/adapter-node';
import tailwind from '@tailwindcss/vite';

export default defineConfig({
  plugins: [
    tailwind(),
    sveltekit({
      adapter: adapter(),
      paths: { base: '/dashboard' },
      csp: {
        directives: {
          'script-src': ['self'],
          'frame-ancestors': ['none'],
          'object-src': ['none'],
          'base-uri': ['none'],
        },
      },
    }),
  ],
});
