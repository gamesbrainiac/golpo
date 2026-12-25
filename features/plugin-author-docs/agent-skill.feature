@plugin-author-docs @tooling
Feature: Skill for agents that write a plugin
  One skill source ships in the SDK package, is placed in every new project and
  is mirrored into the repository, and the commands it names are run by CI.

  Scenario: Skill ships with the package and the project
    When the SDK package contents are listed and a new plugin project is created
    Then the package lists the skill and the project holds an identical copy of it for each agent tool

  Scenario: Repository copy differs from the source
    When a repository copy of the skill is edited and the mirror check runs
    Then the check fails naming the copy and the command that regenerates it

  Scenario: Skill commands are run
    When CI executes the commands of the skill in a freshly created project with no network
    Then each skill command succeeds

  Scenario: Stale skill command
    When a command in the skill names a command that the CLI does not have
    Then the skill check fails naming the file and the line
