module.exports = {
  default: {
    paths: ['../features/**/*.feature'],
    tags: '@tooling',
    import: ['test/support/**/*.js', 'test/steps/**/*.js'],
    format: ['summary'],
  },
};
