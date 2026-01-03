require "./awsm"

cli = Awsm::CLI.new
exit_code = cli.run(ARGV)
exit exit_code
