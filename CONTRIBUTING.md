# Contributing to pg_search

First off, if you experience a bug, we welcome you to report it. Please provide a minimal test case showing the code that you ran, its output, and what you expected the output to be instead. If you are able to fix the bug and make a pull request, we are much more likely to get it resolved quickly, but don't feel bad to just report an issue if you don't know how to fix it.

View the [README](./README.md) to see which versions of Ruby, Active Record, and PostgreSQL are supported by pg_search. It can be hard to test against all of the various versions, but please do your best to avoid coding practices that only work in newer versions.

If you have a substantial feature to add, you might want to discuss it first on the [mailing list](https://groups.google.com/forum/#!forum/casecommons-dev). We might have thought hard about it already, and can sometimes help with tips and tricks.

When in doubt, go ahead and make a pull request. If something needs tweaking or rethinking, we will do our best to respond and make that clear.

Don't be discouraged if the maintainers ask you to change your code. We are always appreciative when people work hard to modify our code, but we also have a lot of opinions about coding style and object design.

Refer to the gem as `pg_search` in documentation and naming. Use `PgSearch`
only when referring to the Ruby module.

Our [CI matrix](./.github/workflows/ci.yml) tests every supported Ruby release line against every supported Active Record release line. These combinations must pass. Use a Ruby minor version (such as `4.0`) and an Active Record requirement (such as `~> 8.1.0`) so patch releases are covered without editing the matrix.

The `include` jobs test upcoming changes on one side at a time:

- **Ruby preview or release candidate:** Pin the exact prerelease against the latest stable Active Record. Update that job as new prereleases arrive. When the final release ships, remove the prerelease job and add the Ruby minor version to the required matrix.
- **Ruby development:** Keep a separate `ruby-head` job against the latest stable Active Record, even when a preview is available.
- **Active Record development:** On the latest stable Ruby, test Rails `main` and the `*-stable` branch for each supported Active Record line. When a new line ships, add its release to the required matrix, add its stable branch here, and move the Ruby development and preview jobs to the new release.

These extra jobs are allowed to fail so an upstream change does not block unrelated work. Check their individual test results even when the overall build is green. When dropping support for a release line, remove its jobs and update the minimum versions in the [gemspec](./pg_search.gemspec) and [README](./README.md#requirements).

To run a matrix job locally, start with the Ruby version from that job. To test a released Active Record line, such as 8.0:

```sh
unset ACTIVE_RECORD_BRANCH
export ACTIVE_RECORD_VERSION="~> 8.0.0"
bundle install
bundle exec rake
```

To test a Rails branch, such as `main`:

```sh
unset ACTIVE_RECORD_VERSION
export ACTIVE_RECORD_BRANCH=main
bundle install
bundle exec rake
```

Last, but not least, have fun! pg_search is a labor of love.