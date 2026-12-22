use strict;
use warnings FATAL => 'all';
use Test::More tests => 20;
use File::Temp qw(tempdir);

# Tests utl_ShellQuote(), and that utl_ConcatenateListOfFiles(),
# utl_FileRemoveList() and utl_FileRemoveUsingSystemRm() handle file
# names containing characters the shell treats specially (space, |, ;,
# quotes, $, backquote, *, ...) as literal names: the right files are
# read, written and removed, and no part of a name is run as a command.

BEGIN {
    use_ok( 'sqp_opts'  ) || print "Bail out!\n";
    use_ok( 'sqp_utils' ) || print "Bail out!\n";
    use_ok( 'sqp_ofile' ) || print "Bail out!\n";
}
my %opt_HH = ();
my @opt_order_A = ();
# need to define options that are used by any subroutines we test
opt_Add("-v",     "boolean", 0, 1, undef, undef, "be verbose",      "be verbose",      \%opt_HH, \@opt_order_A);
opt_Add("--keep", "boolean", 0, 1, undef, undef, "leave tmp files", "leave tmp files", \%opt_HH, \@opt_order_A);
opt_SetByUser("-v",     0, \%opt_HH);
opt_SetByUser("--keep", 0, \%opt_HH);

# work in a new empty directory so we can check that nothing unexpected is created
my $tmpdir = tempdir("sqp-shellquote-XXXXXX", TMPDIR => 1, CLEANUP => 1);
chdir($tmpdir) || die "ERROR unable to chdir to $tmpdir";

#######################################
# utl_ShellQuote() tests
is(utl_ShellQuote("a/b.c_d-e+f,g:h=i\@j%k9"), "a/b.c_d-e+f,g:h=i\@j%k9", "utl_ShellQuote() leaves an ordinary name unchanged");
is(utl_ShellQuote("a b"),  "'a b'",         "utl_ShellQuote() quotes a name with a space");
is(utl_ShellQuote("a'b"),  "'a'\\''b'",     "utl_ShellQuote() escapes a single quote");
is(utl_ShellQuote(""),     "''",            "utl_ShellQuote() quotes the empty string");

# names the shell would otherwise interpret; the CANARY names would
# create a file named CANARY* if any part of them were run as a command
my @nasty_A = ("f|true", "f;touch CANARY1", "f\$(touch CANARY2)", "f`touch CANARY3`",
               "f 'q' \"dq\"", "f*", "f&touch CANARY4", "f>CANARY5", "f\\x", "f\ttab", "-dash");
my $nasty_str = join("", @nasty_A);
my $ok = 1;
foreach my $s (@nasty_A) {
  if(`printf '%s' @{[utl_ShellQuote($s)]}` ne $s) { $ok = 0; }
}
is($ok, 1, "utl_ShellQuote() output is read back by the shell as the original string");

#######################################
# utl_ConcatenateListOfFiles() with unsafe names
my @file_A = ();
my $exp_str = "";
for(my $i = 0; $i < scalar(@nasty_A); $i++) {
  my $file = "in." . $nasty_A[$i];
  open(OUT, ">", $file) || die "ERROR unable to open $file for writing";
  print OUT "line $i\n";
  close(OUT);
  push(@file_A, $file);
  $exp_str .= "line $i\n";
}
my $outfile = "out file;true";
utl_ConcatenateListOfFiles(\@file_A, $outfile, "02-shellquote.t", \%opt_HH, undef);
my @lines_A = ();
utl_FileLinesToArray($outfile, 0, \@lines_A, undef);
is(join("", map { $_ . "\n" } @lines_A), $exp_str, "utl_ConcatenateListOfFiles() correct output with unsafe file names");
my $nleft = 0;
foreach my $file (@file_A) { if(-e $file) { $nleft++; } }
is($nleft, 0, "utl_ConcatenateListOfFiles() removed all input files with unsafe names");
my @canary_A = glob("CANARY*");
is(scalar(@canary_A), 0, "utl_ConcatenateListOfFiles() ran no part of a file name as a command");
my @all_A = glob("* .*");
@all_A = grep { $_ ne "." && $_ ne ".." } @all_A;
is(join(",", @all_A), $outfile, "utl_ConcatenateListOfFiles() created only the output file");
unlink $outfile;

# enough long unsafe names that the command is split and the
# subroutine calls itself recursively (> 20K characters)
@file_A = ();
$exp_str = "";
my $long = "x" x 100;
for(my $i = 1; $i <= 400; $i++) {
  my $file = "in $long|true;$i";
  open(OUT, ">", $file) || die "ERROR unable to open $file for writing";
  print OUT "$i\n";
  close(OUT);
  push(@file_A, $file);
  $exp_str .= "$i\n";
}
$outfile = "rec out|true";
utl_ConcatenateListOfFiles(\@file_A, $outfile, "02-shellquote.t", \%opt_HH, undef);
@lines_A = ();
utl_FileLinesToArray($outfile, 0, \@lines_A, undef);
is(join("", map { $_ . "\n" } @lines_A), $exp_str, "utl_ConcatenateListOfFiles() correct output with 400 long unsafe names (recursive)");
@all_A = glob("* .*");
@all_A = grep { $_ ne "." && $_ ne ".." } @all_A;
is(join(",", @all_A), $outfile, "utl_ConcatenateListOfFiles() recursive: only the output file is left");
unlink $outfile;

#######################################
# utl_FileRemoveList() and utl_FileRemoveUsingSystemRm() with unsafe names
@file_A = ();
foreach my $s (@nasty_A) {
  my $file = "rm." . $s;
  open(OUT, ">", $file) || die "ERROR unable to open $file for writing";
  close(OUT);
  push(@file_A, $file);
}
# a file that a glob in an unquoted name would also match; must survive
open(OUT, ">", "rm.f*keep") || die "ERROR unable to open rm.f*keep for writing";
close(OUT);
utl_FileRemoveList(\@file_A, "02-shellquote.t", \%opt_HH, undef);
$nleft = 0;
foreach my $file (@file_A) { if(-e $file) { $nleft++; } }
is($nleft, 0, "utl_FileRemoveList() removed all files with unsafe names");
ok(-e "rm.f*keep", "utl_FileRemoveList() did not remove a file matched only by a glob");
@canary_A = glob("CANARY*");
is(scalar(@canary_A), 0, "utl_FileRemoveList() ran no part of a file name as a command");
unlink "rm.f*keep";

my $file = "single f;touch CANARY6 'x'";
open(OUT, ">", $file) || die "ERROR unable to open $file for writing";
close(OUT);
utl_FileRemoveUsingSystemRm($file, "02-shellquote.t", \%opt_HH, undef);
ok(! -e $file, "utl_FileRemoveUsingSystemRm() removed a file with an unsafe name");
@canary_A = glob("CANARY*");
is(scalar(@canary_A), 0, "utl_FileRemoveUsingSystemRm() ran no part of the file name as a command");

# ordinary names: commands are unchanged (no quotes added)
my $cmd_file = "cmds.txt";
open(my $cmd_FH, ">", $cmd_file) || die "ERROR unable to open $cmd_file for writing";
my %FH_H = ("cmd" => $cmd_FH);
@file_A = ("a.1", "b.2");
foreach my $f (@file_A) { open(OUT, ">", $f) || die; print OUT "$f\n"; close(OUT); }
utl_ConcatenateListOfFiles(\@file_A, "ab.out", "02-shellquote.t", \%opt_HH, \%FH_H);
close($cmd_FH);
@lines_A = ();
utl_FileLinesToArray($cmd_file, 0, \@lines_A, undef);
is(join("\n", @lines_A), "cat a.1 b.2 > ab.out\nrm  a.1 b.2", "commands for ordinary file names are unchanged");

chdir("/");
