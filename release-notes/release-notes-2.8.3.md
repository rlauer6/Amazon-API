# Release Notes — Amazon::API 2.8.3

**Released:** 2026-12-27  
**Author:** Rob Lauer \<rclauer@gmail.com\>

## Overview

Version 2.8.3 fixes three problems with the endpoint resolution
introduced in 2.8.0. The most important one could send requests to AWS
when you had asked for a different URL, such as LocalStack. All users
of 2.8.0, 2.8.1 and 2.8.2 should upgrade.

---

## Important: Custom URLs Were Not Always Used

In versions 2.8.0 through 2.8.2, a client created with `url` or
`localstack` could send some of its requests to **the real AWS
endpoint** instead of the URL you supplied. For example:

```perl
my $dynamodb = Amazon::API::DynamoDB->new( url => 'http://localhost:8000' );

$dynamodb->ListTables;                             # http://localhost:8000
$dynamodb->DescribeTable( { TableName => 'foo' } ); # sent to AWS!
```

This affected operations that supply their own endpoint parameters,
including most DynamoDB and S3 operations and all ACM operations. Other
operations used your URL as expected.

**If you used 2.8.0, 2.8.1 or 2.8.2 with LocalStack, DynamoDB Local, a
VPC endpoint or any other custom URL, and valid AWS credentials were
available, some of those requests may have reached your AWS account.**
Check the account for unexpected changes.

A URL that you supply to `new` or `set_url` is now used for every
request.

---

## Bug Fixes

### Some Services Could Not Be Used

Creating a client for ACM or Neptune Graph failed if the class was
generated from recent Botocore metadata:

```
endpoint parameter 'ServiceType' is required
```

These services have more than one endpoint, and the right one depends
on the operation. `Amazon::API` tried to choose it in `new`, before the
operation was known. It now waits until you call an operation.

### One Request Could Affect the Next

An operation with its own endpoint could leave that endpoint behind for
the next operation. For example, if an EventBridge `PutEvents` request
with an `EndpointId` failed, later requests from the same client failed
too. Each request now starts from the client's own endpoint.

### Prebuilt Request Objects and Raw Content

The endpoint is now also resolved for each request when you pass a
request object that you created yourself, or raw content instead of a
hash.

---

## Changes

- **S3 and custom URLs:** S3 requests now use path style
  (`http://localhost:4566/my-bucket`) when you supply a URL, as Botocore
  does. Set `use_force_path_style => 0` to use the bucket name as part of
  the host.
- **`get_url` may return `undef`:** for services such as ACM, there is
  no URL until you call an operation.
- **`Content-Type`:** `; charset=utf-8` is no longer added to the
  `Content-Type` request header.
- **Unresolved endpoints:** `submit` now throws an exception if there is
  no URL for the request.

### Dependency Changes

| Dependency | Change |
|---|---|
| `Log::Log4perl::Level` | Removed from `requires`; included with `Log::Log4perl` |
| `Role::Tiny::With` | Removed from `requires`; included with `Role::Tiny` |

### Tests

- `t/26-deferred-endpoint.t` — services whose endpoint depends on the
  operation
- `t/26-request-endpoint.t` — custom URLs, and requests that must not
  affect each other

Neither test needs a network connection, credentials or a Botocore
checkout.

### Build System

These changes only affect you if you build `Amazon::API` from source.

- Updated the files managed by `CPAN::Maker::Bootstrapper`. **GNU Make
  4.3 or later is now required.**
- `make build-ci` now builds a copy of your working directory instead of
  cloning the repository.
- New targets include `real-quick`, `tidy-changed`, `test-author`,
  `test-smoke` and `archive`.
- Fixed how `make check-botocore-version` finds the latest Botocore
  release.

---

## Upgrade Notes

- Most programs need no changes. You do not need to regenerate your
  service classes.
- If you call `get_url` right after `new`, check for `undef`.
- If you use S3 with a custom URL and rely on the bucket name being in
  the host, set `use_force_path_style => 0`.
