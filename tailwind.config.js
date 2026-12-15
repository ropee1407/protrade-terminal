// Tailwind build config (v4.15): npm run build:css writes assets/app.css from the classes used in index.html.
// Classes assembled at runtime must be listed in safelist (the browser test fails on any class without CSS).
module.exports = {
  content: ['./index.html', './desk.js', './js/**/*.js'],
  darkMode: 'class',
  safelist: ['text-left', 'text-right', 'text-center'],
  theme: {
    extend: {
      fontFamily: { sans: ['Inter', 'sans-serif'], mono: ['JetBrains Mono', 'monospace'] },
      colors: { slate: { 850: '#151e2e', 950: '#020617' }, term: '#0a0f1c' },
    },
  },
};
