import tsPlugin from '@typescript-eslint/eslint-plugin';
import prettier from 'eslint-config-prettier';

// Rules for packages/shared. The website and the admin panel have their own.
export default [
  { ignores: ['**/node_modules/', '**/.next/', '**/dist/', '**/.turbo/'] },
  ...tsPlugin.configs['flat/recommended'],
  prettier,
  {
    files: ['**/*.ts', '**/*.tsx'],
    rules: {
      '@typescript-eslint/no-unused-vars': ['warn', { argsIgnorePattern: '^_' }],
      '@typescript-eslint/no-explicit-any': 'warn',
    },
  },
];
