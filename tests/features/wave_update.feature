Feature: The workflow that updates packages between the tiers of a release wave
  The convergence engine starts it with the packages to update. This repository's runs are public, so
  of release-state's state.json only what is about these packages may leave the job that reads it.

  Scenario: The engine finds the run by its name, and takes its answer only at a tag of pubfleet
    When I read the wave update workflow
    Then only a dispatch with a wave, a tier, the updates and the versions starts it
    And its name is the wave's and the tier's
    And it calls pubfleet's wave-update.yml at a release tag

  Scenario: What is said of merging names no other repository
    Given state.json marks "one" and "secret" for the merge queue, and lists "two"
    When the wave update reads it for "one" and "two"
    Then it hands on the queue of "one" alone, with the automerge switch for Terraform

  Scenario: A state that can't be read stops the run, and nothing of it is quoted
    Given state.json has another shape
    When the wave update reads it for "one" and "two"
    Then it stops there, without a word of the file
