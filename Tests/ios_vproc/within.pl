# within.pl SECONDS COMMAND...: the command's status, or 128 and the number of the signal that ended
# it. One that takes longer gets SIGKILL: the app's shell outlives an alarm of its own. With WITHIN_PID
# set, the command's process id goes into the file of that name. IOS_HOST_PATIENCE=N gives N times as long.
use strict;
use warnings;
my ($seconds, @command) = @ARGV;
my $note = delete $ENV{WITHIN_PID};
my $pid = fork();
die "fork: $!\n" unless defined $pid;
if (!$pid) {
    exec { $command[0] } @command;
    die "$command[0]: $!\n";
}
if (defined $note) {
    open(my $file, '>', $note) or die "$note: $!\n";
    print $file "$pid\n";
    close($file);
}
$SIG{ALRM} = sub { kill 'KILL', $pid };
alarm $seconds * ($ENV{IOS_HOST_PATIENCE} || 1);
1 while waitpid($pid, 0) != $pid;
exit($? & 127 ? 128 + ($? & 127) : $? >> 8);
