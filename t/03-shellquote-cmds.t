use strict;
use warnings FATAL => 'all';
use Test::More;
use File::Temp qw(tempdir);
use Cwd qw(getcwd);

# Tests that the functions that run md5sum, makeblastdb, esl-translate,
# esl-reformat and esl-alimerge treat file paths and executable paths
# containing characters the shell treats specially (space, |, ;, $(...),
# quotes) as literal names, and run no part of them as a command, and
# that files read by sequip are opened with 3-argument open(), so a file
# name ending in '|' is not run as a command.
#
# Each name that would run a command if it reached the shell unquoted
# creates a file named CANARY*; the test checks that none is created.
#
# The makeblastdb and Easel tests need $VADRBLASTDIR and $VADREASELDIR
# (set by a VADR installation) and Bio::Easel, and are skipped otherwise.

BEGIN {
    use_ok( 'sqp_opts'    ) || print "Bail out!\n";
    use_ok( 'sqp_utils'   ) || print "Bail out!\n";
    use_ok( 'sqp_ofile'   ) || print "Bail out!\n";
    use_ok( 'sqp_seq'     ) || print "Bail out!\n";
    use_ok( 'sqp_seqfile' ) || print "Bail out!\n";
}
my %opt_HH = ();
my @opt_order_A = ();
# need to define options that are used by any subroutines we test
opt_Add("-v",     "boolean", 0,     1, undef, undef, "be verbose",              "be verbose",              \%opt_HH, \@opt_order_A);
opt_Add("--keep", "boolean", 0,     1, undef, undef, "leave tmp files",         "leave tmp files",         \%opt_HH, \@opt_order_A);
opt_Add("--ttbl", "integer", 1,     1, undef, undef, "use translation table <n>", "use translation table <n>", \%opt_HH, \@opt_order_A);
opt_SetByUser("-v",     0, \%opt_HH);
opt_SetByUser("--keep", 0, \%opt_HH);

my $tmpdir = tempdir("sqp-shellquote-cmds-XXXXXX", TMPDIR => 1, CLEANUP => 1);
chdir($tmpdir) || die "ERROR unable to chdir to $tmpdir";

# unsafe parts of file names; the CANARY parts would create a file if run
my @nasty_A = (" sp|touch CANARY1;", ";touch CANARY2;", "\$(touch CANARY3)", "`touch CANARY4`", "'q\" x");
my $nasty = join("", @nasty_A);

sub write_file {
  my ($file, $str) = @_;
  open(my $fh, ">", $file) || die "ERROR unable to open $file for writing";
  print $fh $str;
  close($fh);
}
sub ncanary {
  my @canary_A = glob("CANARY*");
  return scalar(@canary_A);
}

#######################################
# utl_FileMd5()
my $md5_file = "md5 $nasty.txt";
write_file($md5_file, "abc\n");
my $md5 = utl_FileMd5($md5_file, "03-shellquote-cmds.t", \%opt_HH, undef);
is($md5, "0bee89b07a248e27c83fc3d5951213c1", "utl_FileMd5() correct checksum for a file with an unsafe name");
is(ncanary(), 0, "utl_FileMd5() ran no part of the file name as a command");
write_file("md5\\back.txt", "abc\n");
is(utl_FileMd5("md5\\back.txt", "03-shellquote-cmds.t", \%opt_HH, undef), "0bee89b07a248e27c83fc3d5951213c1", "utl_FileMd5() correct checksum for a file name with a backslash");

#######################################
# 3-argument open(): a name ending in '|' is a file, not a command
my $pipe_file = "touch CANARY5 |";
write_file($pipe_file, "line1\nline2\n");
is(utl_FileCountLines($pipe_file, undef), 2, "utl_FileCountLines() reads a file whose name ends in '|'");
my @lines_A = ();
utl_FileLinesToArray($pipe_file, 1, \@lines_A, undef);
is(join(",", @lines_A), "line1,line2", "utl_FileLinesToArray() reads a file whose name ends in '|'");
is(ncanary(), 0, "file names ending in '|' are not run as commands");
unlink $pipe_file;

#######################################
# makeblastdb, esl-translate, esl-reformat, esl-alimerge
SKIP: {
  my $blastdir = $ENV{"VADRBLASTDIR"};
  my $easeldir = $ENV{"VADREASELDIR"};
  my $have_easel = eval { require Bio::Easel::SqFile; 1; };
  skip "VADRBLASTDIR/VADREASELDIR not set or Bio::Easel not available", 10
      if((! defined $blastdir) || (! defined $easeldir) || (! $have_easel) ||
         (! -x "$blastdir/makeblastdb") || (! -x "$easeldir/esl-translate") ||
         (! -x "$easeldir/esl-reformat") || (! -x "$easeldir/esl-alimerge"));

  # executables reached through a directory with an unsafe name
  my $bindir = "bin $nasty";
  mkdir($bindir) || die "ERROR unable to create $bindir";
  foreach my $exec ("$blastdir/makeblastdb", "$easeldir/esl-translate", "$easeldir/esl-reformat", "$easeldir/esl-alimerge") {
    my $base = $exec; $base =~ s/^.*\///;
    symlink($exec, "$bindir/$base") || die "ERROR unable to symlink $exec";
  }

  # sqf_BlastDbCreate(): makeblastdb's own -in option splits a path on
  # spaces, so this input name uses ${IFS} where the others use a space
  my $prot_file = "prot|touch\${IFS}CANARY6;\$(touch\${IFS}CANARY7)'q.fa";
  write_file($prot_file, ">p1\nMKPGFKPGF\n");
  sqf_BlastDbCreate("$bindir/makeblastdb", "prot", $prot_file, \%opt_HH, undef);
  ok(-s "$prot_file.psq", "sqf_BlastDbCreate() built a db for a file with an unsafe name, using an executable path with an unsafe name");
  is(ncanary(), 0, "sqf_BlastDbCreate() ran no part of a path as a command");

  # sqf_EslTranslateCdsToFastaFile(): CDS is ATG + 8 codons + TAA
  my $cds_file = "cds $nasty.fa";
  my $out_root = "root $nasty";
  write_file($cds_file, ">CDS.1/1..30:+\nATGAAACCCGGGTTTAAACCCGGGTTTTAA\n");
  my @ftr_info_AH = ({ "type" => "CDS", "coords" => "1..30:+" });
  my $prot_out = "translated.fa";
  open(my $prot_FH, ">", $prot_out) || die "ERROR unable to open $prot_out";
  sqf_EslTranslateCdsToFastaFile($prot_FH, "$bindir/esl-translate", $cds_file, $out_root, \@ftr_info_AH, \%opt_HH, undef);
  close($prot_FH);
  @lines_A = ();
  utl_FileLinesToArray($prot_out, 1, \@lines_A, undef);
  is(join(",", @lines_A), ">CDS.1/1..30:+,MKPGFKPGF", "sqf_EslTranslateCdsToFastaFile() correct translation with unsafe paths");
  is(ncanary(), 0, "sqf_EslTranslateCdsToFastaFile() ran no part of a path as a command");

  # sqf_EslReformatRun()
  my $ref_in  = "reformat in $nasty.fa";
  my $ref_out = "reformat out $nasty.fa";
  write_file($ref_in, ">s1\nacgtacgt\n");
  sqf_EslReformatRun("$bindir/esl-reformat", "-u", $ref_in, $ref_out, "fasta", "fasta", \%opt_HH, undef);
  @lines_A = ();
  utl_FileLinesToArray($ref_out, 1, \@lines_A, undef);
  is(join(",", @lines_A), ">s1,ACGTACGT", "sqf_EslReformatRun() correct output with unsafe paths and an option string");
  is(ncanary(), 0, "sqf_EslReformatRun() ran no part of a path as a command");

  # sqf_EslAlimergeListRun()
  # esl-alimerge splits the names inside the list file on whitespace, so
  # the listed alignment names (which never reach the shell) have no spaces
  my $stk1 = "aln1|x;\$(y)'q.stk";
  my $stk2 = "aln2|x;\$(y)'q.stk";
  write_file($stk1, "# STOCKHOLM 1.0\ns1 ACGU\n#=GC RF xxxx\n//\n");
  write_file($stk2, "# STOCKHOLM 1.0\ns2 ACGA\n#=GC RF xxxx\n//\n");
  my $list_file = "list $nasty.txt";
  write_file($list_file, "$stk1\n$stk2\n");
  my $merged = "merged $nasty.afa";
  sqf_EslAlimergeListRun("$bindir/esl-alimerge", $list_file, "--rna", $merged, "afa", \%opt_HH, undef);
  @lines_A = ();
  utl_FileLinesToArray($merged, 1, \@lines_A, undef);
  is(join(",", @lines_A), ">s1,ACGU,>s2,ACGA", "sqf_EslAlimergeListRun() correct output with unsafe paths and an option string");
  is(ncanary(), 0, "sqf_EslAlimergeListRun() ran no part of a path as a command");

  # ordinary paths give unchanged commands
  my $cmd_file = "cmds.txt";
  open(my $cmd_FH, ">", $cmd_file) || die "ERROR unable to open $cmd_file for writing";
  my %FH_H = ("cmd" => $cmd_FH);
  write_file("plain.fa", ">s1\nacgt\n");
  sqf_EslReformatRun("$easeldir/esl-reformat", "-u", "plain.fa", "plain.out.fa", "fasta", "fasta", \%opt_HH, \%FH_H);
  sqf_BlastDbCreate("$blastdir/makeblastdb", "nucl", "plain.fa", \%opt_HH, \%FH_H);
  close($cmd_FH);
  @lines_A = ();
  utl_FileLinesToArray($cmd_file, 1, \@lines_A, undef);
  is(join("\n", @lines_A),
     "$easeldir/esl-reformat --informat fasta -u fasta plain.fa > plain.out.fa\n$blastdir/makeblastdb -in plain.fa -dbtype nucl > /dev/null",
     "commands for ordinary paths are unchanged (no quotes added)");
  is(ncanary(), 0, "no CANARY file created anywhere in the test");
}

chdir("/");
done_testing();
