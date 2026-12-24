/// Step definitions for the `build-flavours` domain features. Every step throws until the
/// task named by its scenario's `@wip` tag (OPN-114 and the tasks before it) implements it.
library;

import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

void registerBuildFlavoursSteps(StepRegistry registry) {
  registry.define(
    'a backup exported by a library with a signed-in plugin',
    (ctx, args) =>
        _pending('a backup exported by a library with a signed-in plugin'),
  );
  registry.define(
    'a backup exported in the store flavour',
    (ctx, args) => _pending('a backup exported in the store flavour'),
  );
  registry.define(
    'a backup made by a newer app version',
    (ctx, args) => _pending('a backup made by a newer app version'),
  );
  registry.define(
    'a plugin requests a credit spend',
    (ctx, args) => _pending('a plugin requests a credit spend'),
  );
  registry.define(
    'an unsigned plugin is installed',
    (ctx, args) => _pending('an unsigned plugin is installed'),
  );
  registry.define(
    'each safety scenario produces the same result in both flavours',
    (ctx, args) => _pending(
      'each safety scenario produces the same result in both flavours',
    ),
  );
  registry.define(
    'it contains no plugin secrets, tokens or content keys',
    (ctx, args) =>
        _pending('it contains no plugin secrets, tokens or content keys'),
  );
  registry.define(
    'it is imported in the open flavour',
    (ctx, args) => _pending('it is imported in the open flavour'),
  );
  registry.define(
    'no setting skips the confirmation',
    (ctx, args) => _pending('no setting skips the confirmation'),
  );
  registry.define(
    'remote content or a plugin response asks to enable open-only features',
    (ctx, args) => _pending(
      'remote content or a plugin response asks to enable open-only features',
    ),
  );
  registry.define(
    'the backup is imported',
    (ctx, args) => _pending('the backup is imported'),
  );
  registry.define(
    'the backup is inspected',
    (ctx, args) => _pending('the backup is inspected'),
  );
  registry.define(
    'the flavour under test',
    (ctx, args) => _pending('the flavour under test'),
  );
  registry.define(
    'the full unverified warning is required',
    (ctx, args) => _pending('the full unverified warning is required'),
  );
  registry.define(
    'the host-owned confirmation sheet is shown',
    (ctx, args) => _pending('the host-owned confirmation sheet is shown'),
  );
  registry.define(
    'the import is refused with a message to update the app',
    (ctx, args) =>
        _pending('the import is refused with a message to update the app'),
  );
  registry.define(
    'the library appears in the open flavour',
    (ctx, args) => _pending('the library appears in the open flavour'),
  );
  registry.define(
    'the observable results are compared',
    (ctx, args) => _pending('the observable results are compared'),
  );
  registry.define(
    'the open flavour is running',
    (ctx, args) => _pending('the open flavour is running'),
  );
  registry.define(
    'the open-only features remain absent',
    (ctx, args) => _pending('the open-only features remain absent'),
  );
  registry.define(
    'the plugin asks the user to sign in again',
    (ctx, args) => _pending('the plugin asks the user to sign in again'),
  );
  registry.define(
    'the progress and bookmarks appear in the open flavour',
    (ctx, args) =>
        _pending('the progress and bookmarks appear in the open flavour'),
  );
  registry.define(
    'the request is ignored',
    (ctx, args) => _pending('the request is ignored'),
  );
  registry.define(
    'the risk tick is required',
    (ctx, args) => _pending('the risk tick is required'),
  );
  registry.define(
    'the safety scenarios run against the store flavour and the open flavour',
    (ctx, args) => _pending(
      'the safety scenarios run against the store flavour and the open flavour',
    ),
  );
  registry.define(
    'the store flavour is running',
    (ctx, args) => _pending('the store flavour is running'),
  );
}
