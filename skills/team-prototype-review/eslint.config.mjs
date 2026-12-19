import js from '@eslint/js'
import globals from 'globals'
export default [
  { ignores: ['assets/vendor/**'] },
  js.configs.recommended,
  { linterOptions: { noInlineConfig: true }, languageOptions: { ecmaVersion: 2023, globals: globals.node } },
  { files: ['assets/*.js'], languageOptions: { globals: globals.browser } },
  { files: ['assets/bridge.js'], languageOptions: { globals: { htmlToImage: 'readonly' } } },
]
