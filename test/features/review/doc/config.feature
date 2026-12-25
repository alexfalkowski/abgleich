@manual @commands @docreview
Feature: Configure documentation reviews independently

  Background:
    Given AI doc reviews are configured for this repository

  Scenario: Refuse to start without a documentation model
    Given the doc review configuration has "no model"
    When the operator starts the worker
    Then the worker should refuse to start

  Scenario: Wake the documentation reviewer on request with the default schedule
    Given the doc review configuration has "the default schedule"
    And a pull request from "the repository" for branch "contribution" is "waiting for checks"
    When a maintainer with "write" access comments "/ab review doc"
    Then the doc review should identify the request and revisions
