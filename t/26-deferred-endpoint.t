#!/usr/bin/env perl

use strict;
use warnings;

use Amazon::API;
use Amazon::API::Botocore::Shape::Utils qw(register_service_shapes);
use Amazon::API::EndpointResolver;
use English qw(-no_match_vars);
use Test::More;

{
  package Local::EndpointAPI;

  use parent qw(Amazon::API);

  sub submit { die 'unexpected network request'; }
}

my $rules = {
  version => '1.0',
  parameters => {
    Region      => { type => 'String', required => 1 },
    ServiceType => { type => 'String', required => 1 },
  },
  rules => [
    {
      type => 'endpoint',
      conditions => [],
      endpoint => {
        url => 'https://{ServiceType}.{Region}.example.invalid',
        properties => {},
        headers => {},
      },
    },
  ],
};

my $shapes = {
  ListRequest => { type => 'structure', members => {} },
  MemberRequest => {
    type => 'structure',
    members => {
      Target => { shape => 'String', contextParam => { name => 'ServiceType' } },
    },
  },
  String => { type => 'string' },
};

register_service_shapes( 'EndpointAPI', $shapes );

my $operations = {
  ListCertificates => {
    http => { method => 'POST' },
    input => { shape => 'ListRequest' },
    staticContextParams => { ServiceType => { value => 'acm' } },
  },
  OtherOperation => {
    http => { method => 'POST' },
    staticContextParams => { ServiceType => { value => 'other' } },
  },
  MemberOperation => {
    http => { method => 'POST' },
    input => { shape => 'MemberRequest' },
  },
  MissingContext => {
    http => { method => 'POST' },
  },
};

########################################################################
sub new_api {
########################################################################
  my (%options) = @_;

  return Local::EndpointAPI->new(
    service => 'acm',
    region => 'us-east-1',
    no_logger => 1,
    credentials => bless( {}, 'Local::Credentials' ),
    user_agent => bless( {}, 'Local::UserAgent' ),
    botocore_metadata => { protocol => 'json', jsonVersion => '1.1' },
    botocore_operations => $operations,
    botocore_shapes => $shapes,
    endpoint_rule_set => $rules,
    %options,
  );
}

{
  no warnings qw(redefine once);

  # The synthetic model has no partition functions and needs no metadata files.
  local *Amazon::API::EndpointResolver::_load_partitions = sub { return {}; };

  subtest 'deferred operation endpoint' => sub {
    my $api = new_api();

    ok !defined $api->get_url, 'construction defers required operation context';
    ok !defined $api->get_resolved_endpoint, 'no provisional endpoint';

    eval { Amazon::API::submit($api); };
    like $EVAL_ERROR, qr/endpoint not resolved/sm, 'unresolved URL cannot be submitted';

    $api->set_action('ListCertificates');
    $api->init_botocore_request({});
    is $api->get_url, 'https://acm.us-east-1.example.invalid', 'static context with hash input';

    $api->set_action('OtherOperation');
    $api->init_botocore_request();
    is $api->get_url, 'https://other.us-east-1.example.invalid', 'parameterless operation re-resolves';

    $api->set_action('MissingContext');
    eval { $api->init_botocore_request(); };
    like $EVAL_ERROR, qr/endpoint parameter 'ServiceType' is required/sm, 'missing context rejected at request time';
    ok !defined $api->get_url, 'previous endpoint discarded on failure';

    $api->set_action('ListCertificates');
    my $request = $api->create_botocore_request( parameters => {} );
    $api->init_botocore_request($request);
    is $api->get_url, 'https://acm.us-east-1.example.invalid', 'retry using a prebuilt shape';

    $api->set_action('MemberOperation');
    $api->init_botocore_request( { Target => 'member' } );
    is $api->get_url, 'https://member.us-east-1.example.invalid', 'request member supplies context';

    eval { $api->invoke_api( 'MissingContext', q{{}} ); };
    like $EVAL_ERROR, qr/endpoint parameter 'ServiceType' is required/sm, 'raw request cannot reuse previous endpoint';
  };

  subtest 'eager and explicit endpoints' => sub {
    my $default_rules = {
      %{$rules},
      parameters => {
        %{ $rules->{parameters} },
        ServiceType => { type => 'String', required => 1, default => 'default' },
      },
    };

    my $api = new_api( endpoint_rule_set => $default_rules );
    is $api->get_url, 'https://default.us-east-1.example.invalid', 'default permits eager resolution';

    $api = new_api(
      botocore_client_context_params => { ServiceType => {} },
      client_context_params => { ServiceType => 'client' },
    );
    is $api->get_url, 'https://client.us-east-1.example.invalid', 'client context permits eager resolution';

    $api = new_api( url => 'https://explicit.example.invalid' );
    is $api->get_url, 'https://explicit.example.invalid', 'explicit URL preserved during construction';

    $api->set_action('MissingContext');
    $api->init_botocore_request();
    is $api->get_url, 'https://explicit.example.invalid', 'no operation context leaves explicit URL intact';

    my $invalid_rules = {
      %{$default_rules},
      rules => [
        { type => 'error', conditions => [], error => 'invalid endpoint configuration' },
      ],
    };
    eval { new_api( endpoint_rule_set => $invalid_rules ); };
    like $EVAL_ERROR, qr/invalid endpoint configuration/sm, 'rule errors are not suppressed';
  };
}

done_testing;

1;
