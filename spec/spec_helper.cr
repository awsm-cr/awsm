require "spec"
require "file_utils"

# Silence logit during tests

# Ensure spec/fixtures exists for file-based tests
FileUtils.mkdir_p("spec/fixtures")

require "../src/awsm"
