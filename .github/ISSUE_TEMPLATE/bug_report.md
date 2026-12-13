name: Bug Report
description: Report a bug in ServerCTL (OpsDeck)
title: "[Bug]: "
labels: ["bug"]
body:
  - type: markdown
    attributes:
      value: Thanks for taking the time to report a bug! Please make sure you do not include any private IP addresses, hostnames, passwords, or API tokens.
  - type: textarea
    id: description
    attributes:
      label: What happened?
      description: Clear description of the bug and what you expected to happen.
    validations:
      required: true
  - type: textarea
    id: steps
    attributes:
      label: Steps to reproduce
      placeholder: |
        1. Connect to server via ...
        2. Open ...
        3. Click ...
    validations:
      required: true
  - type: input
    id: macos_version
    attributes:
      label: macOS & Xcode / Swift version
      placeholder: "e.g. macOS 15.2, Swift 6.0"
    validations:
      required: true
  - type: input
    id: target_os
    attributes:
      label: Target server OS (if relevant)
      placeholder: "e.g. Ubuntu 24.04 LTS"
