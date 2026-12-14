// 这个示例项目把页面放在 src/ui，数据库操作由服务端负责。
export default [
  { linterOptions: { noInlineConfig: true } },
  {
    files: ['src/ui/**/*.{js,mjs}'],
    rules: {
      'no-restricted-imports': ['error', {
        patterns: [{
          group: ['@app/db', '@app/db/**'],
          message: '页面通过 @app/api 读取数据，数据库模块只供服务端使用。',
        }],
      }],
    },
  },
]
