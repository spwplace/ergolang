%% ═══════════════════════════════════════════════════════════════════════════
%% ERGOLANG v0.2: Programs as Sheaf Sections
%%
%% A language where programs are local sections over a context space.
%% - Tags define topology (open sets)
%% - Δ is structured (list of clashes, not a scalar)
%% - ? (observe) is irreversible (cuts backtracking)
%% - ~ (explore) is reversible (choice points)
%% - Rigidity controls merge failure
%%
%% "Stop calling it a Sheaf until you define the Open Sets." - Fair. Now we do.
%% ═══════════════════════════════════════════════════════════════════════════

:- module(ergo, [
    repl/0,
    parse/2,
    eval/4,
    new_ctx/1,
    new_ctx/3,
    glue/3,
    overlap/3
]).

:- use_module(library(ordsets)).
:- use_module(library(assoc)).

:- discontiguous token/3.

%% ═══════════════════════════════════════════════════════════════════════════
%% LEXER (DCG)
%% Tokenizes ergolang source into a list of tokens
%% ═══════════════════════════════════════════════════════════════════════════

%% tokenize(+Codes, -Tokens)
tokenize(Codes, Tokens) :-
    phrase(tokens(Tokens), Codes).

tokens([T|Ts]) --> whites, token(T), !, tokens(Ts).
tokens([]) --> whites.

%% Whitespace and comments
whites --> [C], { code_type(C, space) }, !, whites.
whites --> "%", comment_rest, !, whites.
whites --> [].

comment_rest --> [C], { C \= 0'\n }, !, comment_rest.
comment_rest --> [0'\n].
comment_rest --> [].

%% Semantic charges
token(charge(assert))  --> "!".
token(charge(observe)) --> "?".
token(charge(explore)) --> "~".
token(charge(unify))   --> "&".

%% Multi-char operators (must come before single-char)
token(glue_op)         --> "=>>".
token(arrow)           --> "<-".
token(assign)          --> ":=".

%% Brackets and delimiters
token(lbracket)        --> "[".
token(rbracket)        --> "]".
token(lbrace)          --> "{".
token(rbrace)          --> "}".
token(lparen)          --> "(".
token(rparen)          --> ")".
token(comma)           --> ",".
token(dot)             --> ".".
token(equals)          --> "=".

%% Keywords
token(kw_section)      --> "section", lookahead_non_alnum.
token(kw_rho)          --> "rho", lookahead_non_alnum.
token(kw_defect)       --> "defect", lookahead_non_alnum.

%% Numbers (float or int)
token(number(N)) --> digit(D), digits(Ds), opt_decimal(Dec),
    { append([D|Ds], Dec, All), number_codes(N, All) }.

digit(D) --> [D], { code_type(D, digit) }.
digits([D|Ds]) --> digit(D), !, digits(Ds).
digits([]) --> [].

opt_decimal([0'.|Ds]) --> ".", digits(Ds), { Ds \= [] }, !.
opt_decimal([]) --> [].

%% Identifiers and atoms
token(ident(Name)) --> ident_start(C), ident_rest(Cs),
    { atom_codes(Name, [C|Cs]) }.

ident_start(C) --> [C], { code_type(C, alpha) ; C = 0'_ }.
ident_rest([C|Cs]) --> [C], { code_type(C, alnum) ; C = 0'_ }, !, ident_rest(Cs).
ident_rest([]) --> [].

%% Lookahead for keyword boundaries
lookahead_non_alnum, [C] --> [C], { \+ code_type(C, alnum), C \= 0'_ }.
lookahead_non_alnum --> \+ [_].

%% ═══════════════════════════════════════════════════════════════════════════
%% PARSER (DCG over token list)
%% Builds AST from tokens
%% ═══════════════════════════════════════════════════════════════════════════

%% parse(+Codes, -AST)
parse(Codes, AST) :-
    tokenize(Codes, Tokens),
    phrase(program(AST), Tokens).

%% Program: list of declarations
program(program(Decls)) --> declarations(Decls).

declarations([D|Ds]) --> declaration(D), !, declarations(Ds).
declarations([]) --> [].

%% Declarations
declaration(section(Name, Tags, Rho, Body)) -->
    [kw_section, ident(Name)],
    tag_list(Tags),
    opt_rigidity(Rho),
    [lbrace], statements(Body), [rbrace].

declaration(Stmt) --> statement(Stmt).

%% Tag list: [tag1, tag2, ...]
tag_list(Tags) --> [lbracket], tag_items(Tags), [rbracket].
tag_list([]) --> [].

tag_items([T|Ts]) --> [ident(T)], ([comma] -> tag_items(Ts) ; { Ts = [] }).
tag_items([]) --> [].

%% Optional rigidity: (rho=0.5)
opt_rigidity(Rho) --> [lparen, kw_rho, equals, number(Rho), rparen].
opt_rigidity(0.5) --> [].

%% Statements
statements([S|Ss]) --> statement(S), !, statements(Ss).
statements([]) --> [].

statement(assert(E)) --> [charge(assert)], expr(E), [dot].
statement(observe(E)) --> [charge(observe)], expr(E), [dot].
statement(explore(E)) --> [charge(explore)], expr(E), [dot].
statement(unify(A, B)) --> [charge(unify)], expr(A), [comma], expr(B), [dot].
statement(bind(Name, E)) --> [ident(Name), arrow], expr(E), [dot].
statement(expr(E)) --> expr(E), [dot].

%% Expressions
expr(E) --> expr_glue(E).

expr_glue(glue(L, R)) --> expr_primary(L), [glue_op], !, expr_glue(R).
expr_glue(E) --> expr_primary(E).

expr_primary(charged(assert, E)) --> [charge(assert)], expr_atom(E).
expr_primary(charged(observe, E)) --> [charge(observe)], expr_atom(E).
expr_primary(charged(explore, E)) --> [charge(explore)], expr_atom(E).
expr_primary(charged(unify, E)) --> [charge(unify)], expr_atom(E).
expr_primary(E) --> expr_atom(E).

expr_atom(call(Name, Args)) --> [ident(Name), lparen], arg_list(Args), [rparen].
expr_atom(atom(Name)) --> [ident(Name)].
expr_atom(number(N)) --> [number(N)].
expr_atom(list(Es)) --> [lbracket], expr_list(Es), [rbracket].
expr_atom(E) --> [lparen], expr(E), [rparen].

arg_list([A|As]) --> expr(A), ([comma] -> arg_list(As) ; { As = [] }).
arg_list([]) --> [].

expr_list([E|Es]) --> expr(E), ([comma] -> expr_list(Es) ; { Es = [] }).
expr_list([]) --> [].

%% ═══════════════════════════════════════════════════════════════════════════
%% CONTEXT: The Data Structure
%% ctx(Id, Tags, Sections, Rigidity, Δ)
%%   - Tags: ordset of atoms (topological location)
%%   - Sections: list of terms (local facts)
%%   - Rigidity: float 0-1
%%   - Δ: list of clash(T1, T2) (structured defect)
%% ═══════════════════════════════════════════════════════════════════════════

%% new_ctx(-Ctx)
%% Create a fresh empty context
new_ctx(ctx(Id, [], [], 0.5, [])) :-
    gensym(ctx_, Id).

%% new_ctx(+Tags, +Rigidity, -Ctx)
%% Create a context with specific tags and rigidity
new_ctx(Tags, Rho, ctx(Id, SortedTags, [], Rho, [])) :-
    list_to_ord_set(Tags, SortedTags),
    gensym(ctx_, Id).

%% ctx_id(+Ctx, -Id)
ctx_id(ctx(Id, _, _, _, _), Id).

%% ctx_tags(+Ctx, -Tags)
ctx_tags(ctx(_, Tags, _, _, _), Tags).

%% ctx_sections(+Ctx, -Sections)
ctx_sections(ctx(_, _, Secs, _, _), Secs).

%% ctx_rigidity(+Ctx, -Rho)
ctx_rigidity(ctx(_, _, _, Rho, _), Rho).

%% ctx_defect(+Ctx, -Delta)
ctx_defect(ctx(_, _, _, _, Delta), Delta).

%% ═══════════════════════════════════════════════════════════════════════════
%% OVERLAP: The Hard Problem
%% Two terms "overlap" if they have the same functor/arity
%% and unification FAILS (disagreement on shared topic)
%% ═══════════════════════════════════════════════════════════════════════════

%% overlap(+Sections1, +Sections2, -Clashes)
%% Find all pairs of terms that clash (same topic, different values)
overlap(S1, S2, Clashes) :-
    findall(
        clash(T1, T2),
        (   member(T1, S1),
            member(T2, S2),
            terms_clash(T1, T2)
        ),
        Clashes
    ).

%% terms_clash(+T1, +T2)
%% Two terms clash if they have the same functor/arity but fail to unify
terms_clash(T1, T2) :-
    functor(T1, F, A),
    functor(T2, F, A),
    \+ unify_with_occurs_check(T1, T2).

%% ═══════════════════════════════════════════════════════════════════════════
%% GLUING: Topology + Rigidity
%% Merge two contexts, detecting clashes and checking rigidity
%% ═══════════════════════════════════════════════════════════════════════════

%% glue(+Ctx1, +Ctx2, -GluedCtx)
%% Attempts to merge two contexts
%% Throws shatter(Clashes) if rigidity is high and clashes exist
glue(ctx(_, Tags1, S1, Rho1, Delta1),
     ctx(_, Tags2, S2, Rho2, Delta2),
     ctx(Id, TagsM, SM, RhoM, DeltaM)) :-

    % Topology: merge tags (union of open sets)
    ord_union(Tags1, Tags2, TagsM),

    % Find clashes on overlap
    overlap(S1, S2, NewClashes),

    % Average rigidity
    RhoM is (Rho1 + Rho2) / 2,

    % Rigidity check: high rigidity + clashes = shatter
    (   NewClashes \= [], RhoM > 0.7
    ->  throw(shatter(NewClashes))
    ;   true
    ),

    % Merge sections and defects
    append(S1, S2, SM),
    append(Delta1, Delta2, DeltaOld),
    append(DeltaOld, NewClashes, DeltaM),

    gensym(ctx_, Id).

%% ═══════════════════════════════════════════════════════════════════════════
%% ASSERT: Add to local section with clash detection
%% ═══════════════════════════════════════════════════════════════════════════

%% assert_in(+Ctx, +Fact, -NewCtx)
%% Add a fact to the context, detecting clashes with existing facts
assert_in(ctx(Id, Tags, Secs, Rho, Delta), Fact,
          ctx(Id, Tags, [Fact|Secs], Rho, DeltaNew)) :-
    overlap([Fact], Secs, NewClashes),
    append(Delta, NewClashes, DeltaNew).

%% ═══════════════════════════════════════════════════════════════════════════
%% EVALUATOR
%% eval(+Expr, +CtxIn, -Value, -CtxOut)
%% Evaluates expressions with semantic charges
%% ═══════════════════════════════════════════════════════════════════════════

%% Assert: Add fact to section (has causal force)
eval(charged(assert, E), Ctx, asserted(V), NewCtx) :-
    eval(E, Ctx, V, Ctx1),
    (   V = call(F, Args)
    ->  Fact =.. [F|Args]
    ;   Fact = V
    ),
    assert_in(Ctx1, Fact, NewCtx).

%% Observe: IRREVERSIBLE - commits and cuts backtracking
eval(charged(observe, E), Ctx, Result, NewCtx) :-
    eval(E, Ctx, V, Ctx1),
    !,  % CUT: cannot backtrack past observation
    (   V = choice(Choices), Choices \= []
    ->  Choices = [Result|_],  % Commit to first
        Ctx1 = ctx(Id, Tags, Secs, Rho, Delta),
        NewCtx = ctx(Id, Tags, Secs, Rho, [collapsed(Choices, Result)|Delta])
    ;   Result = V,
        NewCtx = Ctx1
    ).

%% Explore: REVERSIBLE - creates choice points
eval(charged(explore, E), Ctx, choice(Vs), Ctx) :-
    findall(V, eval(E, Ctx, V, _), Vs).

%% Unify: Attempt unification, record clash on failure
eval(charged(unify, call(_, [A, B])), Ctx, Result, NewCtx) :-
    eval(A, Ctx, VA, Ctx1),
    eval(B, Ctx1, VB, Ctx2),
    (   unify_with_occurs_check(VA, VB)
    ->  Result = unified(VA),
        NewCtx = Ctx2
    ;   Result = clash,
        Ctx2 = ctx(Id, Tags, Secs, Rho, Delta),
        NewCtx = ctx(Id, Tags, Secs, Rho, [clash(VA, VB)|Delta])
    ).

%% Gluing
eval(glue(L, R), Ctx, glued(VL, VR, GluedCtx), NewCtx) :-
    eval(L, Ctx, VL, Ctx1),
    eval(R, Ctx1, VR, Ctx2),
    (   VL = ctx_ref(CtxL), VR = ctx_ref(CtxR)
    ->  glue(CtxL, CtxR, GluedCtx),
        NewCtx = Ctx2
    ;   GluedCtx = merged(VL, VR),
        NewCtx = Ctx2
    ).

%% Call: look up in sections or call builtin
eval(call(Name, Args), Ctx, Result, NewCtx) :-
    eval_args(Args, Ctx, EvalArgs, NewCtx),
    (   builtin(Name, EvalArgs, Result)
    ->  true
    ;   Ctx = ctx(_, _, Secs, _, _),
        Goal =.. [Name|EvalArgs],
        (   member(Goal, Secs)
        ->  Result = Goal
        ;   Result = not_found(Name, EvalArgs)
        )
    ).

%% Atoms
eval(atom(Name), Ctx, Name, Ctx).

%% Numbers
eval(number(N), Ctx, N, Ctx).

%% Lists
eval(list(Es), Ctx, Vs, NewCtx) :-
    eval_args(Es, Ctx, Vs, NewCtx).

%% Sections become context references
eval(section(_Name, Tags, Rho, Body), Ctx, ctx_ref(SecCtx), NewCtx) :-
    new_ctx(Tags, Rho, SecCtx0),
    eval_statements(Body, SecCtx0, SecCtx),
    NewCtx = Ctx.

%% Helper: evaluate argument list
eval_args([], Ctx, [], Ctx).
eval_args([E|Es], Ctx, [V|Vs], NewCtx) :-
    eval(E, Ctx, V, Ctx1),
    eval_args(Es, Ctx1, Vs, NewCtx).

%% Helper: evaluate statements in sequence
eval_statements([], Ctx, Ctx).
eval_statements([S|Ss], Ctx, NewCtx) :-
    eval_statement(S, Ctx, Ctx1),
    eval_statements(Ss, Ctx1, NewCtx).

eval_statement(assert(E), Ctx, NewCtx) :-
    eval(charged(assert, E), Ctx, _, NewCtx).
eval_statement(observe(E), Ctx, NewCtx) :-
    eval(charged(observe, E), Ctx, _, NewCtx).
eval_statement(explore(E), Ctx, NewCtx) :-
    eval(charged(explore, E), Ctx, _, NewCtx).
eval_statement(bind(Name, E), Ctx, NewCtx) :-
    eval(E, Ctx, V, Ctx1),
    assert_in(Ctx1, binding(Name, V), NewCtx).
eval_statement(expr(E), Ctx, NewCtx) :-
    eval(E, Ctx, _, NewCtx).

%% Builtins
builtin(defect, [], Delta) :-
    % This needs the current context - handled specially in REPL
    Delta = context_required.

builtin(add, [A, B], R) :- number(A), number(B), R is A + B.
builtin(sub, [A, B], R) :- number(A), number(B), R is A - B.
builtin(mul, [A, B], R) :- number(A), number(B), R is A * B.
builtin(div, [A, B], R) :- number(A), number(B), B \= 0, R is A / B.

%% ═══════════════════════════════════════════════════════════════════════════
%% REPL: Interactive Read-Eval-Print Loop
%% ═══════════════════════════════════════════════════════════════════════════

repl :-
    new_ctx(Ctx),
    format('~n'),
    format('  ergolang v0.2~n'),
    format('  Programs as Sheaf Sections~n'),
    format('~n'),
    format('  Charges:~n'),
    format('    ! assert   (add fact to section)~n'),
    format('    ? observe  (irreversible - cuts backtracking)~n'),
    format('    ~ explore  (reversible - creates choice points)~n'),
    format('    & unify    (attempt unification, record clash on failure)~n'),
    format('~n'),
    format('  Tags define topology. Delta is structured [clash(A,B), ...].~n'),
    format('  Type :help for commands, :quit to exit.~n'),
    format('~n'),
    repl_loop(Ctx).

repl_loop(Ctx) :-
    prompt_with_defect(Ctx),
    read_line_to_string(user_input, Input),
    (   Input == end_of_file
    ->  format('~nGoodbye.~n')
    ;   handle_input(Input, Ctx, NewCtx),
        repl_loop(NewCtx)
    ).

prompt_with_defect(ctx(_, _, _, _, Delta)) :-
    length(Delta, N),
    (   N > 0
    ->  format('ergo[~c=~w]> ', [0'Δ, N])  % Δ symbol
    ;   format('ergo> ')
    ),
    flush_output.

handle_input(Input, Ctx, NewCtx) :-
    (   string_concat(":", _, Input)
    ->  handle_command(Input, Ctx, NewCtx)
    ;   Input == ""
    ->  NewCtx = Ctx
    ;   process_input(Input, Ctx, NewCtx)
    ).

%% Commands
handle_command(":quit", _, _) :-
    format('Goodbye.~n'),
    halt.

handle_command(":help", Ctx, Ctx) :-
    format('~nCommands:~n'),
    format('  :quit    - exit~n'),
    format('  :help    - show this help~n'),
    format('  :ctx     - show current context~n'),
    format('  :delta   - show structured defect~n'),
    format('  :clear   - clear context~n'),
    format('~n').

handle_command(":ctx", Ctx, Ctx) :-
    Ctx = ctx(Id, Tags, Secs, Rho, Delta),
    format('~nContext: ~w~n', [Id]),
    format('  Tags:     ~w~n', [Tags]),
    format('  Rigidity: ~2f~n', [Rho]),
    format('  Sections: ~w~n', [Secs]),
    format('  |Delta|:  ~w~n', [Delta]),
    length(Delta, N),
    format('  Defects:  ~w~n~n', [N]).

handle_command(":delta", Ctx, Ctx) :-
    Ctx = ctx(_, _, _, _, Delta),
    format('~nStructured Defect (Delta):~n'),
    (   Delta == []
    ->  format('  (none)~n')
    ;   forall(member(C, Delta), format('  ~w~n', [C]))
    ),
    format('~n').

handle_command(":clear", _, NewCtx) :-
    new_ctx(NewCtx),
    format('Context cleared.~n').

handle_command(Cmd, Ctx, Ctx) :-
    format('Unknown command: ~w~n', [Cmd]).

%% Process ergolang input
process_input(Input, Ctx, NewCtx) :-
    string_codes(Input, Codes),
    (   catch(
            (   parse(Codes, AST),
                eval_program(AST, Ctx, NewCtx)
            ),
            Error,
            (   handle_error(Error),
                NewCtx = Ctx
            )
        )
    ->  true
    ;   format('Parse error.~n'),
        NewCtx = Ctx
    ).

%% Evaluate a program (list of declarations)
eval_program(program([]), Ctx, Ctx).
eval_program(program([D|Ds]), Ctx, NewCtx) :-
    eval_decl(D, Ctx, Ctx1),
    eval_program(program(Ds), Ctx1, NewCtx).

eval_decl(section(Name, Tags, Rho, Body), Ctx, NewCtx) :-
    new_ctx(Tags, Rho, SecCtx0),
    eval_statements(Body, SecCtx0, SecCtx),
    ctx_defect(SecCtx, Delta),
    length(Delta, N),
    format('Section ~w created: ~w clashes~n', [Name, N]),
    assert_in(Ctx, section_ref(Name, SecCtx), NewCtx).

eval_decl(Stmt, Ctx, NewCtx) :-
    eval_statement(Stmt, Ctx, NewCtx).

%% Error handling
handle_error(shatter(Clashes)) :-
    format('~nSHATTER! High rigidity + clashes:~n'),
    forall(member(C, Clashes), format('  ~w~n', [C])),
    format('~n').

handle_error(Error) :-
    format('Error: ~w~n', [Error]).

%% ═══════════════════════════════════════════════════════════════════════════
%% MAIN ENTRY POINT
%% ═══════════════════════════════════════════════════════════════════════════

:- initialization(main, main).

main :-
    current_prolog_flag(argv, Args),
    (   Args = []
    ->  repl
    ;   Args = [File|_]
    ->  run_file(File)
    ).

run_file(File) :-
    read_file_to_string(File, Contents, []),
    string_codes(Contents, Codes),
    new_ctx(Ctx),
    (   catch(
            (   parse(Codes, AST),
                eval_program(AST, Ctx, _FinalCtx)
            ),
            Error,
            handle_error(Error)
        )
    ->  true
    ;   format('Failed to parse/eval file: ~w~n', [File]),
        halt(1)
    ).
